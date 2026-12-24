import SwiftData
import SwiftUI
import UserNotifications
#if os(iOS) && !targetEnvironment(macCatalyst)
import ActivityKit
#endif

/// Only the current case's timing and ordinal leave the app.
private struct ActiveCase: Equatable {
    let id: UUID
    let start: Date
    let number: Int

    init?(_ shift: Shift?) {
        guard let shift, let running = shift.runningCase else { return nil }
        id = running.id
        start = running.startAt
        number = (shift.sortedCases.firstIndex { $0.id == running.id } ?? 0) + 1
    }
}

final class CaseNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = CaseNotificationDelegate()
    static let prefix = "running-case."

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.identifier.hasPrefix(Self.prefix) ? [.banner, .sound] : []
    }
}

@MainActor
private enum CaseAlerts {
    static func sync(_ current: ActiveCase?) async -> String? {
        #if os(iOS) && !targetEnvironment(macCatalyst)
        for activity in Activity<CaseAttributes>.activities {
            if activity.attributes.caseID != current?.id {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard !Task.isCancelled else { return nil }
        if let current, ActivityAuthorizationInfo().areActivitiesEnabled {
            let state = CaseAttributes.ContentState(number: current.number, start: current.start)
            let content = ActivityContent(state: state, staleDate: nil)
            if let existing = Activity<CaseAttributes>.activities.first(where: { $0.attributes.caseID == current.id }) {
                if existing.content.state != state { await existing.update(content) }
            } else {
                // Live Activities are optional. A failed request must never block reminders.
                _ = try? Activity.request(attributes: CaseAttributes(caseID: current.id), content: content)
            }
        }
        #endif

        let center = UNUserNotificationCenter.current()
        let prefix = CaseNotificationDelegate.prefix
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        guard !Task.isCancelled else { return nil }

        let key = current.map { "\(prefix)\($0.id).\(Int($0.start.timeIntervalSince1970)).\($0.number)." }
        func obsolete(_ id: String) -> Bool {
            id.hasPrefix(prefix) && !(key.map { id.hasPrefix($0) } ?? false)
        }
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter(obsolete))
        center.removeDeliveredNotifications(withIdentifiers: delivered.map { $0.request.identifier }.filter(obsolete))
        guard let current, let key else { return nil }

        let settings = await center.notificationSettings()
        guard !Task.isCancelled else { return nil }
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let permission = await center.notificationSettings()
        guard !Task.isCancelled else { return nil }
        guard permission.authorizationStatus != .denied else {
            return "15-minute reminders are off. Enable notifications in Settings."
        }

        // Four recurring minute/second pairs, anchored in UTC to handle hour
        // boundaries, travel and DST. Invoices reserve at most 60 other slots.
        let content = UNMutableNotificationContent()
        content.title = "Case \(current.number) is running"
        content.body = "If the case has ended, open AnesPay to stop the timer."
        content.sound = .default
        content.threadIdentifier = prefix
        let calendar = Calendar(identifier: .gregorian)
        let utc = TimeZone(secondsFromGMT: 0)!
        for index in 0..<4 {
            let id = key + String(index)
            guard !pending.contains(where: { $0.identifier == id }) else { continue }
            let date = current.start.addingTimeInterval(Double(index + 1) * 15 * 60)
            let parts = calendar.dateComponents(in: utc, from: date)
            let match = DateComponents(timeZone: utc, minute: parts.minute, second: parts.second)
            let trigger = UNCalendarNotificationTrigger(dateMatching: match, repeats: true)
            do {
                try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            } catch {
                return "Couldn’t schedule all reminders. Check notification settings."
            }
            if Task.isCancelled { return nil }
        }
        return permission.soundSetting == .enabled ? nil : "Reminder sounds are off. Check notification settings."
    }
}

struct CaseStatus: ViewModifier {
    @MainActor
    static func refreshSavedCase(in context: ModelContext) async {
        guard let shifts = try? context.fetch(FetchDescriptor<Shift>(sortBy: [SortDescriptor(\.date, order: .reverse)])) else { return }
        _ = await CaseAlerts.sync(ActiveCase(shifts.first { $0.isCaseTracked && $0.runningCase != nil }))
    }

    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Query(sort: \Shift.date, order: .reverse) private var shifts: [Shift]
    @State private var notice: String?
    @State private var refresh = 0
    @Binding var tab: AppTab

    private struct Update: Equatable {
        let active: ActiveCase?
        let refresh: Int
    }

    func body(content: Content) -> some View {
        let active = ActiveCase(shifts.first { $0.isCaseTracked && $0.runningCase != nil })
        VStack(spacing: 0) {
            if let active {
                VStack(spacing: 4) {
                    Button { tab = .today } label: {
                        HStack {
                            Label("Case \(active.number)", systemImage: "waveform.path.ecg")
                            Spacer()
                            Text(active.start, style: .timer)
                                .monospacedDigit()
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("case.elapsed")
                        }
                        .font(.headline)
                        .foregroundStyle(Color.accent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityHint("Shows Today")
                    .accessibilityIdentifier("case.status")
                    if let notice {
                        Button {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                openURL(url)
                            }
                        } label: {
                            Label(notice, systemImage: "bell.slash").font(.footnote).frame(minHeight: 44)
                        }
                    }
                }
                .padding(.horizontal)
                .background(.regularMaterial)
            }
            content
        }
        .onOpenURL { url in
            if url.scheme == "anespaylab", url.host == "case" { tab = .today }
        }
        .onChange(of: phase) { _, phase in
            if phase == .active { refresh += 1 }
        }
        .task(id: Update(active: active, refresh: refresh)) {
            let result = await CaseAlerts.sync(active)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestScenario"), !Task.isCancelled {
                let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
                let times = requests.filter { $0.identifier.hasPrefix(CaseNotificationDelegate.prefix) }
                    .compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }.sorted()
                print("Case reminder check: active=\(active != nil), dates=\(times)")
                #if os(iOS) && !targetEnvironment(macCatalyst)
                print("Case Live Activities: \(Activity<CaseAttributes>.activities.count)")
                #endif
            }
            #endif
            if !Task.isCancelled { notice = result }
        }
    }
}
