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

    private static func terms(for site: Site) -> WatchSiteTerms {
        WatchSiteTerms(employerID: site.employer?.id, rate: site.baseAmount,
                       minimumHours: site.employer?.dailyMinimumHours,
                       roundUpAfter: site.employer?.caseRoundUpAfterHours,
                       roundUpTo: site.employer?.caseRoundUpToHours)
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
                .map { WatchCaseSite(id: $0.id, name: $0.name, terms: terms(for: $0)) },
            running: running,
            completedToday: today.flatMap { $0.cases ?? [] }.filter { !$0.isRunning }.count,
            minutesToday: today.reduce(0) { $0 + CaseTimeCalculator.totalMinutes($1.cases ?? []) },
            generatedAt: now
        )
    }

    func publish(_ state: WatchCaseState) {
        let session = WCSession.default
        guard container?.mainContext.hasChanges == false,
              WCSession.isSupported(), session.activationState == .activated else { return }
        let message = WatchCaseWire.encode(state)
        if session.isWatchAppInstalled {
            try? session.updateApplicationContext(message)
        }
        // Application context is opportunistic and can be delayed even on a
        // reachable pair. Push a live snapshot as well for phone-side edits.
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    private func records(_ context: ModelContext) throws -> ([Site], [Shift]) {
        (try context.fetch(FetchDescriptor<Site>()),
         try context.fetch(FetchDescriptor<Shift>(sortBy: [SortDescriptor(\.date, order: .reverse)])))
    }

    private func handle(_ message: [String: Any]) -> WatchCaseReply {
        guard let command = WatchCaseWire.decode(WatchCaseCommand.self, message) else {
            return WatchCaseReply(error: "Update both AnesPay Lab apps.")
        }
        guard let context = container?.mainContext else {
            return WatchCaseReply(commandID: command.id, error: "Open AnesPay Lab on your iPhone.")
        }
        var attemptedWrite = false
        do {
            guard !context.hasChanges else {
                return WatchCaseReply(commandID: command.id, error: "Finish editing on your iPhone, then sync again.")
            }
            let (sites, shifts) = try records(context)
            let state = Self.snapshot(sites: sites, shifts: shifts)
            func reply(_ result: WatchCaseReply.Result, _ error: String? = nil) -> WatchCaseReply {
                WatchCaseReply(commandID: command.id, result: result, state: state, error: error)
            }
            if command.action == .refresh { return reply(.saved) }

            // A definitive rejection is also durable. An old background
            // delivery must not start recording after the wearer resolves it.
            func reject(_ reason: String) throws -> WatchCaseReply {
                let receipt = WatchCaseReceipt(commandID: command.id, commandData: try JSONEncoder().encode(command))
                receipt.resultRaw = WatchCaseReply.Result.conflict.rawValue
                receipt.errorMessage = reason
                attemptedWrite = true
                context.insert(receipt)
                try context.save()
                return reply(.conflict, reason)
            }

            // Receipts live in the same SwiftData save as the case mutation.
            // Even a replay after a phone edit/deletion cannot recreate it.
            let commandID = command.id
            let receipts = try context.fetch(FetchDescriptor<WatchCaseReceipt>(
                predicate: #Predicate { $0.commandID == commandID }))
            if let receipt = receipts.first {
                guard let saved = try? JSONDecoder().decode(WatchCaseCommand.self, from: receipt.commandData),
                      saved == command else {
                    return reply(.conflict, "The same request ID has different details. Review on iPhone.")
                }
                guard let result = WatchCaseReply.Result(rawValue: receipt.resultRaw) else {
                    return reply(.retry, "Receipt could not be verified. Review on iPhone.")
                }
                return reply(result, receipt.errorMessage)
            }
            guard command.isPlausible(at: Date()) else {
                return try reject("Watch time is ahead of your iPhone. Review the recorded time.")
            }

            let invoices = try context.fetch(FetchDescriptor<Invoice>())
            let calendar = Calendar.current
            func isInvoiced(_ shift: Shift) -> Bool {
                invoices.contains { $0.shiftIDs.contains(shift.id) }
            }
            func isInvoicePeriod(_ date: Date, site: Site) -> Bool {
                invoices.contains {
                    $0.employerID == site.employer?.id &&
                    calendar.startOfDay(for: $0.periodStart) <= calendar.startOfDay(for: date) &&
                    calendar.startOfDay(for: $0.periodEnd) >= calendar.startOfDay(for: date)
                }
            }
            let receipt = WatchCaseReceipt(commandID: command.id, commandData: try JSONEncoder().encode(command))
            switch command.action {
            case .refresh: break
            case .start:
                // Legacy/no-receipt or collision: never recreate an existing ID.
                guard !shifts.contains(where: { ($0.cases ?? []).contains { $0.id == command.id } }) else {
                    return try reject("This case already exists. Review on iPhone.")
                }
                guard let site = sites.first(where: { $0.id == command.siteID && $0.tracksCaseTime }),
                      command.terms == Self.terms(for: site) else {
                    return try reject("Site or pay settings changed. Review the recorded case on iPhone.")
                }
                guard command.serviceDay == calendar.startOfDay(for: command.timestamp) else {
                    return try reject("Service day differs between devices. Review on iPhone.")
                }
                guard !shifts.contains(where: { $0.runningCase != nil }),
                      !shifts.flatMap({ $0.cases ?? [] }).contains(where: { $0.endAt > command.timestamp }) else {
                    return try reject("A later or running case exists on iPhone. Review overlapping times.")
                }
                let existing = CaseTracker.todaysShift(at: site, now: command.timestamp)
                guard !isInvoicePeriod(command.timestamp, site: site),
                      existing.map({ !isInvoiced($0) }) ?? true else {
                    return try reject("This service period is already invoiced. Review on iPhone.")
                }
                // Creating a backdated shift can alter later streak calculations.
                // Allow reconnection after midnight only when no later work exists.
                if existing == nil && shifts.contains(where: {
                    $0.site?.employer?.id == site.employer?.id &&
                    calendar.startOfDay(for: $0.date) > calendar.startOfDay(for: command.timestamp)
                }) {
                    return try reject("Later work is already recorded. Review this earlier case on iPhone.")
                }
                attemptedWrite = true
                context.insert(receipt)
                guard try CaseTracker.startCase(at: site, in: context, now: command.timestamp, caseID: command.id) else {
                    context.rollback()
                    return reply(.retry, "Case could not be started. Sync again.")
                }
            case .stop:
                guard let id = command.caseID,
                      let shift = shifts.first(where: { $0.runningCase?.id == id }),
                      let running = shift.runningCase,
                      command.expectedStart == running.startAt,
                      command.timestamp >= running.startAt,
                      command.timestamp.timeIntervalSince(running.startAt) < CaseTracker.forgottenAfterHours * 3600 else {
                    return try reject("Case changed or needs correction. Review the recorded stop time on iPhone.")
                }
                guard !isInvoiced(shift), let site = shift.site, !isInvoicePeriod(shift.date, site: site) else {
                    return try reject("This case belongs to an invoiced period. Review on iPhone.")
                }
                attemptedWrite = true
                context.insert(receipt)
                try CaseTracker.stopRunningCase(on: shift, in: context, now: command.timestamp)
            }
            let (updatedSites, updatedShifts) = try records(context)
            let updated = Self.snapshot(sites: updatedSites, shifts: updatedShifts)
            // Also refresh notifications/Live Activity when the phone wakes in
            // the background. The case and receipt are already committed.
            Task { await CaseStatus.refreshSavedCase(in: context) }
            publish(updated)
            return WatchCaseReply(commandID: command.id, result: .saved, state: updated)
        } catch {
            if attemptedWrite { context.rollback() }
            return WatchCaseReply(commandID: command.id, error: "Save unconfirmed. Your Watch will retain the request.")
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in replyHandler(WatchCaseWire.encode(handle(message))) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        Task { @MainActor in
            let reply = handle(userInfo)
            // Unlike applicationContext (latest snapshot only), this is a
            // durable per-command acknowledgment. Duplicates are harmless.
            if session.activationState == .activated {
                session.transferUserInfo(WatchCaseWire.encode(reply))
            }
        }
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
