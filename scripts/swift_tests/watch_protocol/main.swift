import Foundation

var count = 0
func check(_ value: @autoclosure () -> Bool, _ name: String) {
    precondition(value(), name)
    count += 1
    print("ok   \(name)")
}
let now = Date(timeIntervalSince1970: 1_800_000_000)
let site = UUID(), employer = UUID()
let terms = WatchSiteTerms(employerID: employer, rate: 400, minimumHours: 5, roundUpAfter: 8, roundUpTo: 10)
let serviceDay = Calendar.current.startOfDay(for: now)
let start = WatchCaseCommand(.start, siteID: site, timestamp: now, terms: terms, serviceDay: serviceDay)
let stop = WatchCaseCommand(.stop, caseID: start.id, timestamp: now.addingTimeInterval(90 * 60), expectedStart: now)
let state = WatchCaseState(sites: [.init(id: site, name: "Example Site", terms: terms)],
                           running: nil, completedToday: 1, minutesToday: 45, generatedAt: now)
let running = WatchRunningCase(id: start.id, siteID: site, number: 2, start: now)
var started = state
started.running = running
started.generatedAt = now.addingTimeInterval(1)
var stopped = state
stopped.completedToday = 2
stopped.minutesToday = 135
stopped.generatedAt = now.addingTimeInterval(90 * 60)
check(WatchCaseWire.decode(WatchCaseCommand.self, WatchCaseWire.encode(start)) == start, "start round-trips with original ID, time and terms")
check(WatchCaseWire.decode(WatchCaseCommand.self, WatchCaseWire.encode(stop)) == stop, "stop preserves target and expected start")
check(start.isPlausible(at: now.addingTimeInterval(60 * 60 * 24)), "offline command does not expire")
check(start.isPlausible(at: now.addingTimeInterval(-5)), "small clock skew accepted")
check(!start.isPlausible(at: now.addingTimeInterval(-6)), "future clock rejected")
check(WatchCaseWire.decode(WatchCaseCommand.self, ["unrecognized": Data()]) == nil, "unknown message rejected")

var box = WatchCaseOutbox()
check(!box.append(start), "requires previously synchronized site")
box.update(state)
check(box.append(start), "offline start accepted locally")
check(box.projected?.running == running, "local timer uses original time and ID")
check(!box.append(start), "duplicate local tap rejected")
check(!box.append(WatchCaseCommand(.start, siteID: site, terms: terms, serviceDay: serviceDay)), "second start prohibited")
check(!box.append(WatchCaseCommand(.stop, caseID: UUID(), timestamp: stop.timestamp, expectedStart: now)), "wrong case stop prohibited")
check(!box.append(WatchCaseCommand(.stop, caseID: start.id, timestamp: now.addingTimeInterval(-1), expectedStart: now)), "negative duration rejected")
check(box.append(stop), "offline stop recorded without iPhone")
check(box.projected?.running == nil && box.pending.count == 2, "offline pair projected stopped with both actions retained")
check(box.projected?.completedToday == 1, "pending cases not counted as saved pay")
box.update(stopped)
check(box.base == state, "late context cannot overwrite pending capture")
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: temp) }
let file = temp.appendingPathComponent("outbox.json")
check(try! WatchCaseDisk.load(from: file) == WatchCaseOutbox(), "first launch opens empty outbox")
try! WatchCaseDisk.save(box, to: file)
var recovered = try! WatchCaseDisk.load(from: file)
check(recovered == box && recovered.head?.timestamp == now, "restart recovers both pending timestamps")
let stopAck = WatchCaseReply(commandID: stop.id, result: .saved, state: stopped)
let startAck = WatchCaseReply(commandID: start.id, result: .saved, state: started)
check(!recovered.receive(stopAck), "out-of-order stop acknowledgment ignored")
check(!recovered.receive(.init(commandID: start.id, result: .retry, error: "Busy")), "transient error retains queue")
check(!recovered.receive(.init(commandID: start.id, result: .saved)), "missing saved state cannot remove head")
check(recovered.receive(startAck), "start acknowledgment removes only start")
check(recovered.head == stop && recovered.projected?.running == nil, "stop remains pending after start saves")
check(!recovered.receive(startAck), "duplicate start acknowledgment ignored")
try! WatchCaseDisk.save(recovered, to: file)
recovered = try! WatchCaseDisk.load(from: file)
check(recovered.head == stop, "restart between acknowledgments preserves stop")
check(recovered.receive(stopAck), "stop acknowledgment saves entire pair")
check(recovered.pending.isEmpty && recovered.projected == stopped, "confirmed totals shown once")
recovered.update(state)
check(recovered.base == stopped, "older phone state ignored")
check(!recovered.receive(stopAck), "duplicate stop acknowledgment ignored")

var conflictBox = box
let conflict = WatchCaseReply(commandID: start.id, result: .conflict, state: state, error: "Site changed")
check(conflictBox.receive(conflict), "conflict recorded")
check(conflictBox.pending.count == 2 && conflictBox.conflict == "Site changed", "conflict never drops captured times")
try! WatchCaseDisk.save(conflictBox, to: file)
conflictBox = try! WatchCaseDisk.load(from: file)
check(conflictBox.pending == box.pending && conflictBox.conflict != nil, "conflict survives restart")
check(!conflictBox.append(WatchCaseCommand(.start, siteID: site, timestamp: stop.timestamp, terms: terms, serviceDay: serviceDay)), "conflict blocks additional starts")
conflictBox.markReviewed()
check(conflictBox.pending.isEmpty && conflictBox.base == nil, "explicit review clears pending only and requires fresh state")
try! Data("broken".utf8).write(to: file)
do {
    _ = try WatchCaseDisk.load(from: file)
    preconditionFailure("Corrupt file must not be treated as empty")
} catch { count += 1; print("ok   corrupt outbox fails closed") }

var phoneStarted = WatchCaseOutbox()
phoneStarted.update(started)
check(phoneStarted.append(stop), "stop a case started on iPhone while offline")
check(phoneStarted.receive(stopAck), "phone-started case stops once saved")
print("\(count) Watch protocol/outbox checks passed.")
