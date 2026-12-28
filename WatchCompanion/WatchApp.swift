import SwiftUI
import WatchKit
import WatchConnectivity

@MainActor
final class WatchCaseClient: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var outbox = WatchCaseOutbox()
    @Published private(set) var connected = false
    @Published private(set) var error: String?
    @Published private(set) var storageFailed = false
    @Published var selectedSite: UUID?
    private var inFlight: UUID?
    private var activated = false
    private let store = URL.applicationSupportDirectory.appendingPathComponent("WatchCases/outbox-v2.json")

    var state: WatchCaseState? { outbox.projected }
    var pendingCount: Int { outbox.pending.count }

    func activate() {
        guard !activated else { return }
        activated = true
        do { outbox = try WatchCaseDisk.load(from: store) }
        catch {
            storageFailed = true
            self.error = "Could not open saved Watch cases. Do not reinstall; review storage."
        }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // Publish the new local state only after an atomic file write. A failed
    // write never signals that a new action or acknowledgment was recorded.
    @discardableResult
    private func persist(_ next: WatchCaseOutbox) -> Bool {
        guard !storageFailed else { return false }
        do {
            try WatchCaseDisk.save(next, to: store)
            outbox = next
            return true
        } catch {
            storageFailed = true
            self.error = "Could not save Watch cases. Existing pending records were retained."
            WKInterfaceDevice.current().play(.failure)
            return false
        }
    }

    func start(at site: WatchCaseSite) {
        let now = Date()
        record(WatchCaseCommand(.start, siteID: site.id, timestamp: now,
                                terms: site.terms, serviceDay: Calendar.current.startOfDay(for: now)))
    }

    func stop(_ running: WatchRunningCase) {
        record(WatchCaseCommand(.stop, caseID: running.id, expectedStart: running.start))
    }

    private func record(_ command: WatchCaseCommand) {
        var next = outbox
        guard next.append(command) else {
            error = "Case status or time changed. Review before recording."
            WKInterfaceDevice.current().play(.failure)
            return
        }
        guard persist(next) else { return }
        error = nil
        // Local recording is distinct from the phone's saved confirmation.
        WKInterfaceDevice.current().play(command.action == .start ? .start : .stop)
        synchronize()
    }

    // SwiftUI can wake the watch app for a queued phone acknowledgment
    // without presenting its window. Keep the session alive while the pending
    // delegates persist their messages, bounded by the background time budget.
    func processBackgroundDelivery() async {
        activate()
        let session = WCSession.default
        for _ in 0..<40 {
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if session.activationState == .activated && !session.hasContentPending {
                if let head = outbox.head { enqueue(head) }
                return
            }
        }
    }

    func synchronize() {
        guard !storageFailed, outbox.conflict == nil, inFlight == nil,
              WCSession.default.activationState == .activated else { return }
        connected = WCSession.default.isReachable
        if let head = outbox.head {
            if connected {
                send(head)
            } else {
                enqueue(head)
            }
        } else if connected {
            send(WatchCaseCommand(.refresh))
        }
    }

    // The OS queues user info across disconnection/background suspension.
    // The local file remains the source of truth even after the OS delivers it.
    private func enqueue(_ command: WatchCaseCommand) {
        let session = WCSession.default
        guard session.activationState == .activated,
              outbox.head?.id == command.id, outbox.conflict == nil,
              !session.outstandingUserInfoTransfers.contains(where: {
                  WatchCaseWire.decode(WatchCaseCommand.self, $0.userInfo)?.id == command.id
              }) else { return }
        session.transferUserInfo(WatchCaseWire.encode(command))
    }

    private func send(_ command: WatchCaseCommand) {
        inFlight = command.id
        WCSession.default.sendMessage(WatchCaseWire.encode(command), replyHandler: { message in
            Task { @MainActor in
                guard self.inFlight == command.id else { return }
                self.inFlight = nil
                guard let reply = WatchCaseWire.decode(WatchCaseReply.self, message),
                      reply.commandID == command.id else {
                    self.error = "Save unconfirmed. Recorded actions remain on your Watch."
                    if command.action != .refresh { self.enqueue(command) }
                    return
                }
                if command.action == .refresh {
                    if let state = reply.state { self.update(state) }
                    self.error = reply.error
                    // A tap might have been recorded while refresh was in flight.
                    if self.outbox.head != nil { self.synchronize() }
                } else {
                    self.accept(reply)
                }
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                guard self.inFlight == command.id else { return }
                self.inFlight = nil
                self.connected = WCSession.default.isReachable
                self.error = "Waiting for iPhone. Recorded actions are retained."
                if command.action != .refresh { self.enqueue(command) }
                else if let head = self.outbox.head { self.enqueue(head) }
            }
        })
    }

    private func update(_ state: WatchCaseState) {
        var next = outbox
        next.update(state)
        // Equality of state ignores timestamp (for SwiftUI); persist if a newer
        // snapshot is accepted, even if only the stamp changed.
        if next.base?.generatedAt != outbox.base?.generatedAt || next != outbox {
            persist(next)
        }
    }

    private func accept(_ reply: WatchCaseReply) {
        guard let head = outbox.head, reply.commandID == head.id else { return }
        if reply.result == .retry {
            error = reply.error ?? "Waiting to sync with iPhone."
            return
        }
        var next = outbox
        guard next.receive(reply), persist(next) else { return }
        if inFlight == head.id { inFlight = nil }
        // A direct reply may beat an already queued background delivery.
        // Cancellation is an optimization; the phone's receipt handles replay.
        for transfer in WCSession.default.outstandingUserInfoTransfers
            where WatchCaseWire.decode(WatchCaseCommand.self, transfer.userInfo)?.id == head.id {
            transfer.cancel()
        }
        error = reply.error
        WKInterfaceDevice.current().play(reply.result == .saved ? .success : .failure)
        if reply.result == .saved, outbox.head != nil { synchronize() }
    }

    func markReviewed() {
        var next = outbox
        next.markReviewed()
        if persist(next) { error = nil; synchronize() }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.connected = session.isReachable
            if let cached = WatchCaseWire.decode(WatchCaseState.self, session.receivedApplicationContext) {
                self.update(cached)
            }
            self.synchronize()
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.connected = session.isReachable
            self.synchronize()
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let state = WatchCaseWire.decode(WatchCaseState.self, message) else { return }
        Task { @MainActor in self.update(state) }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let state = WatchCaseWire.decode(WatchCaseState.self, applicationContext) else { return }
        Task { @MainActor in self.update(state) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let reply = WatchCaseWire.decode(WatchCaseReply.self, userInfo) else { return }
        Task { @MainActor in self.accept(reply) }
    }
    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error != nil, let command = WatchCaseWire.decode(WatchCaseCommand.self, userInfoTransfer.userInfo) else { return }
        Task { @MainActor in
            if self.outbox.head?.id == command.id {
                self.error = "Transfer interrupted. Pending actions are retained; sync again."
            }
        }
    }
}

@main
struct AnesPayWatchApp: App {
    @StateObject private var client = WatchCaseClient()
    var body: some Scene {
        WindowGroup {
            CaseWatchView(client: client)
                .task { client.activate() }
        }
        .backgroundTask(.watchConnectivity) {
            await client.processBackgroundDelivery()
        }
    }
}

struct CaseWatchView: View {
    @ObservedObject var client: WatchCaseClient
    @Environment(\.scenePhase) private var phase
    @State private var confirmReview = false

    private var site: WatchCaseSite? {
        client.state?.sites.first { $0.id == (client.state?.running?.siteID ?? client.selectedSite) }
            ?? (client.state?.sites.count == 1 ? client.state?.sites.first : nil)
    }
    private var status: (String, String, Color) {
        if client.storageFailed { return ("Storage error", "exclamationmark.triangle.fill", .orange) }
        if client.outbox.conflict != nil { return ("Review on iPhone", "exclamationmark.triangle.fill", .orange) }
        if client.pendingCount > 0 { return ("\(client.pendingCount) pending", "clock.arrow.circlepath", .orange) }
        if !client.connected { return ("Offline", "iphone.slash", .orange) }
        if client.state == nil { return ("Waiting for iPhone", "arrow.clockwise", .orange) }
        if client.error != nil { return ("Check sync", "exclamationmark.circle", .orange) }
        return ("Synced", "checkmark.circle.fill", .green)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Label(status.0, systemImage: status.1)
                        .font(.caption2)
                        .foregroundStyle(status.2)
                    Spacer(minLength: 0)
                    Button { client.synchronize() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sync with iPhone")
                    .disabled(client.storageFailed)
                }
                if let running = client.state?.running {
                    Text(client.pendingCount > 0 ? "Case running" : "Case \(running.number)").font(.headline)
                    Text(running.start, style: .timer).font(.title2.bold().monospacedDigit())
                        .accessibilityLabel("Elapsed case time")
                    Button(role: .destructive) {
                        client.stop(running)
                    } label: { Label("Stop Case", systemImage: "stop.fill") }
                    .tint(.red)
                    .buttonStyle(.borderedProminent)
                    .disabled(client.storageFailed)
                } else if let sites = client.state?.sites, !sites.isEmpty {
                    if sites.count > 1 {
                        Picker("Site", selection: $client.selectedSite) {
                            Text("Choose site").tag(UUID?.none)
                            ForEach(sites) { item in Text(item.name).tag(Optional(item.id)) }
                        }
                    } else if let site {
                        Text(site.name).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Ready").font(.title3.bold())
                    Button {
                        if let site { client.start(at: site) }
                    } label: { Label("Start Case", systemImage: "play.fill") }
                    .tint(.green)
                    .buttonStyle(.borderedProminent)
                    .disabled(client.storageFailed || client.outbox.conflict != nil || site?.terms == nil)
                } else {
                    Text("Open AnesPay Lab on iPhone to sync case-time sites.").font(.caption)
                }
                if let state = client.outbox.base {
                    Text("\(state.completedToday) cases · \(state.minutesToday) min saved")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if let conflict = client.outbox.conflict {
                    Text(conflict).font(.caption).foregroundStyle(.orange)
                    ForEach(client.outbox.pending) { command in
                        VStack(alignment: .leading) {
                            Text(command.action == .start ? "Start" : "Stop").font(.caption.bold())
                            Text(command.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                            if let id = command.siteID, let item = client.outbox.base?.sites.first(where: { $0.id == id }) {
                                Text(item.name).font(.caption2)
                            }
                        }
                    }
                    Button("Mark reviewed") { confirmReview = true }
                        .font(.caption).disabled(client.storageFailed || client.state?.running != nil)
                } else if client.pendingCount > 0 {
                    Text("Recorded here. Waiting for iPhone to save.").font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let error = client.error, client.outbox.conflict == nil {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("AnesPay Lab")
        .confirmationDialog("Remove reviewed pending records?", isPresented: $confirmReview, titleVisibility: .visible) {
            Button("I reconciled these on iPhone", role: .destructive) { client.markReviewed() }
        } message: {
            Text("Only continue after verifying or manually recording every pending time on iPhone. This clears the Watch queue, not the phone.")
        }
        .task(id: phase) {
            guard phase == .active else { return }
            // Live pushes are best effort. When the screen is active only,
            // periodically reconcile with the phone and retry transient errors.
            while !Task.isCancelled {
                client.synchronize()
                do { try await Task.sleep(nanoseconds: 8_000_000_000) }
                catch { return }
            }
        }
    }
}
