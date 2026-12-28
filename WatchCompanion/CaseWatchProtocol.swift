import Foundation

// Versioned messages shared by the two apps. No patient information.
struct WatchSiteTerms: Codable, Equatable {
    let employerID: UUID?
    let rate: Decimal
    let minimumHours: Double?
    let roundUpAfter: Int?
    let roundUpTo: Int?
}

struct WatchCaseSite: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
    var terms: WatchSiteTerms? = nil
}

struct WatchRunningCase: Codable, Equatable {
    let id: UUID
    let siteID: UUID
    let number: Int
    let start: Date
}

struct WatchCaseState: Codable, Equatable {
    var sites: [WatchCaseSite]
    var running: WatchRunningCase?
    var completedToday: Int
    var minutesToday: Int
    var generatedAt: Date = Date()

    // SwiftUI publishes only when the substantive state changes; the timestamp
    // orders snapshots but must not cause a render/publish feedback loop.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sites == rhs.sites && lhs.running == rhs.running &&
        lhs.completedToday == rhs.completedToday && lhs.minutesToday == rhs.minutesToday
    }
}

struct WatchCaseCommand: Codable, Equatable, Identifiable {
    enum Action: String, Codable { case refresh, start, stop }
    let action: Action
    let id: UUID
    let siteID: UUID?
    let caseID: UUID?
    let timestamp: Date
    let expectedStart: Date?
    let terms: WatchSiteTerms?
    let serviceDay: Date?

    init(_ action: Action, siteID: UUID? = nil, caseID: UUID? = nil,
         id: UUID = UUID(), timestamp: Date = Date(), expectedStart: Date? = nil,
         terms: WatchSiteTerms? = nil, serviceDay: Date? = nil) {
        self.action = action
        self.siteID = siteID
        self.caseID = caseID
        self.id = id
        self.timestamp = timestamp
        self.expectedStart = expectedStart
        self.terms = terms
        self.serviceDay = serviceDay
    }

    // Delayed delivery is expected. Reject implausibly future device clocks,
    // not valid timestamps just because the phone was offline.
    func isPlausible(at now: Date) -> Bool {
        timestamp <= now.addingTimeInterval(5)
    }
}

struct WatchCaseReply: Codable {
    enum Result: String, Codable { case saved, retry, conflict }
    var commandID: UUID?
    var result: Result = .retry
    var state: WatchCaseState?
    var error: String?
}

// Only the head is sent. Acknowledgments from duplicate/out-of-order messages
// cannot remove a different command. The base is frozen while capture is pending.
struct WatchCaseOutbox: Codable, Equatable {
    private(set) var base: WatchCaseState?
    private(set) var pending: [WatchCaseCommand] = []
    private(set) var conflict: String?

    var head: WatchCaseCommand? { pending.first }

    var projected: WatchCaseState? {
        guard var state = base else { return nil }
        for command in pending {
            switch command.action {
            case .start:
                guard let siteID = command.siteID else { continue }
                state.running = WatchRunningCase(id: command.id, siteID: siteID,
                    number: state.completedToday + 1, start: command.timestamp)
            case .stop:
                if state.running?.id == command.caseID { state.running = nil }
            case .refresh: break
            }
        }
        return state
    }

    mutating func update(_ state: WatchCaseState) {
        guard pending.isEmpty, base.map({ state.generatedAt >= $0.generatedAt }) ?? true else { return }
        base = state
    }

    @discardableResult
    mutating func append(_ command: WatchCaseCommand) -> Bool {
        guard let projected, !pending.contains(where: { $0.id == command.id }),
              pending.last.map({ command.timestamp >= $0.timestamp }) ?? true else { return false }
        switch command.action {
        case .start:
            guard conflict == nil, projected.running == nil,
                  let site = projected.sites.first(where: { $0.id == command.siteID }),
                  let terms = site.terms, command.terms == terms,
                  command.serviceDay != nil else { return false }
        case .stop:
            guard let running = projected.running, running.id == command.caseID,
                  running.start == command.expectedStart,
                  command.timestamp >= running.start else { return false }
        case .refresh: return false
        }
        pending.append(command)
        return true
    }

    @discardableResult
    mutating func receive(_ reply: WatchCaseReply) -> Bool {
        guard let head, reply.commandID == head.id else { return false }
        switch reply.result {
        case .saved:
            guard let state = reply.state else { return false }
            pending.removeFirst()
            base = state
            conflict = nil
        case .conflict:
            conflict = reply.error ?? "Review this case on your iPhone."
        case .retry:
            return false
        }
        return true
    }

    // Explicitly confirmed by the wearer only after manually reconciling
    // the retained timestamps. This does not change any phone records.
    mutating func markReviewed() {
        guard conflict != nil else { return }
        pending.removeAll()
        base = nil
        conflict = nil
    }
}

enum WatchCaseDisk {
    static func load(from url: URL) throws -> WatchCaseOutbox {
        do { return try JSONDecoder().decode(WatchCaseOutbox.self, from: Data(contentsOf: url)) }
        catch CocoaError.fileReadNoSuchFile { return WatchCaseOutbox() }
    }

    static func save(_ outbox: WatchCaseOutbox, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(outbox).write(to: url, options: .atomic)
    }
}

enum WatchCaseWire {
    static let key = "anes.case.v2"
    static func encode<T: Encodable>(_ value: T) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(value) else { return [:] }
        return [key: data]
    }
    static func decode<T: Decodable>(_ type: T.Type, _ message: [String: Any]) -> T? {
        guard let data = message[key] as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
