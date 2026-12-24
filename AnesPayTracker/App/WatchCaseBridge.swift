#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import SwiftData
import SwiftUI
import WatchConnectivity

@MainActor
final class WatchCaseBridge: NSObject, WCSessionDelegate {
    static let shared = WatchCaseBridge()
    private var container: ModelContainer?

    func activate(_ container: ModelContainer) {
        guard WCSession.isSupported() else { return }
        self.container = container
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    static func snapshot(sites: [Site], shifts: [Shift], now: Date = Date()) -> WatchCaseState {
        let runningShift = shifts.first { $0.isCaseTracked && $0.runningCase != nil }
        let running = runningShift.flatMap { shift -> WatchRunningCase? in
            guard let item = shift.runningCase, let site = shift.site else { return nil }
            return WatchRunningCase(id: item.id, siteID: site.id,
                                    number: (shift.sortedCases.firstIndex { $0.id == item.id } ?? 0) + 1,
                                    start: item.startAt)
        }
        let today = shifts.filter { $0.isCaseTracked && Calendar.current.isDate($0.date, inSameDayAs: now) }
        return WatchCaseState(
            sites: sites.filter(\.tracksCaseTime).sorted { $0.name < $1.name }
                .map { WatchCaseSite(id: $0.id, name: $0.name) },
            running: running,
            completedToday: today.flatMap { $0.cases ?? [] }.filter { !$0.isRunning }.count,
            minutesToday: today.reduce(0) { $0 + CaseTimeCalculator.totalMinutes($1.cases ?? []) }
        )
    }

    func publish(_ state: WatchCaseState) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isWatchAppInstalled else { return }
        try? WCSession.default.updateApplicationContext(WatchCaseWire.encode(state))
    }

    private func records(_ context: ModelContext) throws -> ([Site], [Shift]) {
        (try context.fetch(FetchDescriptor<Site>()),
         try context.fetch(FetchDescriptor<Shift>(sortBy: [SortDescriptor(\.date, order: .reverse)])))
    }

    private func handle(_ message: [String: Any]) -> WatchCaseReply {
        guard let command = WatchCaseWire.decode(WatchCaseCommand.self, message),
              let context = container?.mainContext else {
            return WatchCaseReply(error: "Open AnesPay Lab on your iPhone.")
        }
        var attemptedWrite = false
        do {
            let (sites, shifts) = try records(context)
            let state = Self.snapshot(sites: sites, shifts: shifts)
            if command.action == .refresh { return WatchCaseReply(state: state) }
            guard command.isFresh(at: Date()) else {
                return WatchCaseReply(state: state, error: "Request expired. Check your case and try again.")
            }
            guard !context.hasChanges else {
                return WatchCaseReply(state: state, error: "Finish editing on your iPhone first.")
            }
            // A start uses the command UUID as the persistent case UUID.
            // Duplicate delivery must never create another paid case.
            switch command.action {
            case .refresh: break
            case .start:
                if shifts.contains(where: { ($0.cases ?? []).contains { $0.id == command.id } }) {
                    return WatchCaseReply(state: state)
                }
                guard !shifts.contains(where: { $0.runningCase != nil }),
                      let site = sites.first(where: { $0.id == command.siteID && $0.tracksCaseTime }) else {
                    return WatchCaseReply(state: state, error: "A case is running or the site is unavailable.")
                }
                guard Calendar.current.isDateInToday(command.timestamp) else {
                    return WatchCaseReply(state: state, error: "Start time crossed midnight. Use your iPhone.")
                }
                guard CaseTracker.todaysShift(at: site, now: command.timestamp)?.sortedCases.last.map({ $0.endAt <= command.timestamp }) ?? true else {
                    return WatchCaseReply(state: state, error: "Start time overlaps a saved case. Review on iPhone.")
                }
                attemptedWrite = true
                guard try CaseTracker.startCase(at: site, in: context, now: command.timestamp, caseID: command.id) else {
                    return WatchCaseReply(state: state, error: "The case was not started.")
                }
            case .stop:
                guard let id = command.caseID,
                      let shift = shifts.first(where: { $0.runningCase?.id == id }),
                      let running = shift.runningCase,
                      command.timestamp >= running.startAt,
                      command.timestamp.timeIntervalSince(running.startAt) < CaseTracker.forgottenAfterHours * 3600 else {
                    return WatchCaseReply(state: state, error: "Case changed or needs correction. Review your iPhone.")
                }
                attemptedWrite = true
                try CaseTracker.stopRunningCase(on: shift, in: context, now: command.timestamp)
            }
            let (updatedSites, updatedShifts) = try records(context)
            let updated = Self.snapshot(sites: updatedSites, shifts: updatedShifts)
            // Also synchronize reminders when WatchConnectivity wakes the phone
            // in the background, without waiting for a SwiftUI screen to appear.
            Task { await CaseStatus.refreshSavedCase(in: context) }
            publish(updated)
            return WatchCaseReply(state: updated)
        } catch {
            if attemptedWrite { context.rollback() }
            return WatchCaseReply(error: "Could not confirm the save. Review your iPhone before retrying.")
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in replyHandler(WatchCaseWire.encode(handle(message))) }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if let context = container?.mainContext, let (sites, shifts) = try? records(context) {
                publish(Self.snapshot(sites: sites, shifts: shifts))
            }
        }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}

struct WatchCasePublishing: ViewModifier {
    @Query private var sites: [Site]
    @Query(sort: \Shift.date, order: .reverse) private var shifts: [Shift]
    func body(content: Content) -> some View {
        let state = WatchCaseBridge.snapshot(sites: sites, shifts: shifts)
        content.task(id: state) { WatchCaseBridge.shared.publish(state) }
    }
}
#endif
