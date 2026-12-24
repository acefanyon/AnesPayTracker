#!/usr/bin/env python3
"""Ensure the Watch experiment cannot replace the production iPhone app."""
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
    "context.hasChanges", "command.isFresh", "caseID: command.id",
    "$0.runningCase?.id == id", "CaseTracker.startCase", "CaseTracker.stopRunningCase",
    "attemptedWrite", "context.rollback()"
]:
    assert check in bridge, check
watch = (root / "WatchCompanion/WatchApp.swift").read_text()
assert "client.connected && client.verified && !client.busy" in watch
assert "Result unknown. Refresh before retrying." in watch
assert "decoded.error == nil ? .success : .failure" in watch
assert "sendMessage(" in watch
assert "transferUserInfo(" not in watch  # Offline capture is not enabled in this prototype.
print("Watch lab isolation and live-command safeguards verified.")
