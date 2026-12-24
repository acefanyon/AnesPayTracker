import Foundation

// Shared, versioned messages. Only site labels, timing and opaque IDs travel.
struct WatchCaseSite: Codable, Equatable, Identifiable {
    let id: UUID
    let name: String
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
}

struct WatchCaseCommand: Codable {
    enum Action: String, Codable { case refresh, start, stop }
    let action: Action
    let id: UUID
    let siteID: UUID?
    let caseID: UUID?
    let timestamp: Date

    init(_ action: Action, siteID: UUID? = nil, caseID: UUID? = nil,
         id: UUID = UUID(), timestamp: Date = Date()) {
        self.action = action
        self.siteID = siteID
        self.caseID = caseID
        self.id = id
        self.timestamp = timestamp
    }

    // The first prototype handles immediate requests only. Refuse commands
    // delayed beyond the live session instead of silently changing pay history.
    func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(timestamp)
        return age >= -5 && age <= 120
    }
}

struct WatchCaseReply: Codable {
    var state: WatchCaseState?
    var error: String?
}

enum WatchCaseWire {
    static let key = "anes.case.v1"
    static func encode<T: Encodable>(_ value: T) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(value) else { return [:] }
        return [key: data]
    }
    static func decode<T: Decodable>(_ type: T.Type, _ message: [String: Any]) -> T? {
        guard let data = message[key] as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
