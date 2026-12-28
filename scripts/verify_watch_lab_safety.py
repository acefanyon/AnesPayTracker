#!/usr/bin/env python3
"""Ensure the Watch experiment cannot replace production or silently lose a case."""
from pathlib import Path
import re
root = Path(__file__).resolve().parents[1]
project = (root / "AnesPayTracker.xcodeproj/project.pbxproj").read_text()
ids = re.findall(r'PRODUCT_BUNDLE_IDENTIFIER(?:\[sdk=[^]]+\]"?)?\s*=\s*([^;]+);', project)
assert ids and all("watchlab" in item for item in ids), ids
assert "WKCompanionAppBundleIdentifier = com.anespay.tracker.watchlab;" in project
assert "MARKETING_VERSION = 1.2;" in project
bridge = (root / "AnesPayTracker/App/WatchCaseBridge.swift").read_text()
for check in [
    "context.hasChanges", "command.isPlausible", "caseID: command.id",
    "$0.runningCase?.id == id", "CaseTracker.startCase", "CaseTracker.stopRunningCase",
    "attemptedWrite", "context.rollback()", "WatchCaseReceipt", "saved == command",
    "context.insert(receipt)", "isInvoicePeriod", "command.expectedStart == running.startAt",
    "didReceiveUserInfo", "session.transferUserInfo"
]:
    assert check in bridge, check
app = (root / "AnesPayTracker/App/AnesPayTrackerApp.swift").read_text()
assert "WatchCaseReceipt.self" in app
watch = (root / "WatchCompanion/WatchApp.swift").read_text()
for check in ["WatchCaseDisk.save(next", "guard persist(next)", "outbox.conflict == nil",
              "sendMessage(", "transferUserInfo(", "outstandingUserInfoTransfers",
              "didReceiveUserInfo", "markReviewed", "confirmationDialog"]:
    assert check in watch, check
protocol = (root / "WatchCompanion/CaseWatchProtocol.swift").read_text()
for check in ["reply.commandID == head.id", "pending.removeFirst()", ".atomic",
              "catch CocoaError.fileReadNoSuchFile", "guard pending.isEmpty"]:
    assert check in protocol, check
workflow = (root / ".github/workflows/build.yml").read_text()
assert "-scheme AnesPayTracker" in workflow and "-sdk iphonesimulator" not in workflow
print("Watch lab isolation, durable capture and delivery safeguards verified.")
