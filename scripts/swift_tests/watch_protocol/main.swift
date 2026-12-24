import Foundation

let now = Date(timeIntervalSince1970: 1_800_000_000)
let site = UUID(), active = UUID(), commandID = UUID()
let command = WatchCaseCommand(.start, siteID: site, id: commandID, timestamp: now)
let copy = WatchCaseWire.decode(WatchCaseCommand.self, WatchCaseWire.encode(command))!
precondition(copy.action == .start && copy.siteID == site && copy.id == commandID && copy.timestamp == now)
precondition(command.isFresh(at: now))
precondition(command.isFresh(at: now.addingTimeInterval(120)))
precondition(!command.isFresh(at: now.addingTimeInterval(121)))
precondition(!command.isFresh(at: now.addingTimeInterval(-6)))
let stop = WatchCaseCommand(.stop, caseID: active, timestamp: now)
precondition(WatchCaseWire.decode(WatchCaseCommand.self, WatchCaseWire.encode(stop))?.caseID == active)
precondition(WatchCaseWire.decode(WatchCaseCommand.self, ["unrecognized": Data()]) == nil)
let state = WatchCaseState(sites: [.init(id: site, name: "Example Site")],
                           running: .init(id: active, siteID: site, number: 2, start: now),
                           completedToday: 1, minutesToday: 45)
let result = WatchCaseReply(state: state)
precondition(WatchCaseWire.decode(WatchCaseReply.self, WatchCaseWire.encode(result))?.state == state)
let rejected = WatchCaseReply(error: "Unconfirmed")
precondition(WatchCaseWire.decode(WatchCaseReply.self, WatchCaseWire.encode(rejected))?.state == nil)
print("Watch protocol tests passed.")
