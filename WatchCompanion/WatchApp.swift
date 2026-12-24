import SwiftUI
import WatchKit
import WatchConnectivity

@MainActor
final class WatchCaseClient: NSObject, ObservableObject, WCSessionDelegate {
    @Published var state: WatchCaseState?
    @Published var connected = false
    @Published var busy = false
    @Published var error: String?
    @Published var verified = false
    @Published var selectedSite: UUID?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() { send(WatchCaseCommand(.refresh)) }
    func send(_ command: WatchCaseCommand) {
        guard !busy else { return }
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else {
            connected = false
            verified = false
            error = "iPhone unavailable. Open AnesPay Lab on your phone."
            return
        }
        connected = true
        busy = true; error = nil
        WCSession.default.sendMessage(WatchCaseWire.encode(command), replyHandler: { reply in
            let decoded = WatchCaseWire.decode(WatchCaseReply.self, reply)
            Task { @MainActor in
                self.busy = false
                guard let decoded, let state = decoded.state else {
                    self.verified = false
                    self.error = decoded?.error ?? "Result unknown. Refresh before retrying."
                    WKInterfaceDevice.current().play(.failure)
                    return
                }
                self.state = state
                self.verified = true
                self.error = decoded.error
                if command.action != .refresh {
                    WKInterfaceDevice.current().play(decoded.error == nil ? .success : .failure)
                }
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.busy = false
                self.verified = false
                self.error = "Result unknown. Refresh before retrying."
                WKInterfaceDevice.current().play(.failure)
            }
        })
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            self.connected = session.isReachable
            if let cached = WatchCaseWire.decode(WatchCaseState.self, session.receivedApplicationContext) {
                self.state = cached
            }
            if self.connected { self.refresh() }
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.connected = session.isReachable
            if !self.connected { self.verified = false }
            else { self.refresh() }
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let updated = WatchCaseWire.decode(WatchCaseState.self, applicationContext) else { return }
        Task { @MainActor in
            // A delayed context can predate a reply. Refresh for current state.
            if self.connected { self.refresh() }
            else { self.state = updated; self.verified = false }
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
    }
}

struct CaseWatchView: View {
    @ObservedObject var client: WatchCaseClient
    @Environment(\.scenePhase) private var phase
    private var site: WatchCaseSite? {
        client.state?.sites.first { $0.id == (client.state?.running?.siteID ?? client.selectedSite) }
            ?? (client.state?.sites.count == 1 ? client.state?.sites.first : nil)
    }
    private var canAct: Bool { client.connected && client.verified && !client.busy }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Label(client.verified && client.connected ? "Synced" : "Check iPhone",
                      systemImage: client.verified && client.connected ? "checkmark.circle.fill" : "iphone.slash")
                    .font(.caption2)
                    .foregroundStyle(client.verified && client.connected ? Color.green : Color.orange)
                if let running = client.state?.running {
                    Text("Case \(running.number)").font(.headline)
                    Text(running.start, style: .timer).font(.title2.bold().monospacedDigit())
                        .accessibilityLabel("Elapsed case time")
                    Button(role: .destructive) {
                        client.send(WatchCaseCommand(.stop, caseID: running.id))
                    } label: { Label("Stop Case", systemImage: "stop.fill") }
                    .tint(.red)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canAct)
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
                        if let site { client.send(WatchCaseCommand(.start, siteID: site.id)) }
                    } label: { Label("Start Case", systemImage: "play.fill") }
                    .tint(.green)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canAct || site == nil)
                } else {
                    Text("Open AnesPay Lab and set up a case-time site.").font(.caption)
                }
                if let state = client.state {
                    Text("\(state.completedToday) cases · \(state.minutesToday) min").font(.caption2).foregroundStyle(.secondary)
                }
                if let error = client.error { Text(error).font(.caption).foregroundStyle(.orange) }
                Button { client.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .font(.caption)
                    .disabled(client.busy)
                if client.busy { ProgressView().accessibilityLabel("Confirming with iPhone") }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("AnesPay Lab")
        .onChange(of: phase) { _, phase in if phase == .active { client.refresh() } }
    }
}
