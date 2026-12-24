"""Keep case reminders independent of invoices, with time-only public content."""
from pathlib import Path
import plistlib

root = Path(__file__).resolve().parents[1]
app = root / "AnesPayTracker"
alerts = (app / "App/CaseAlerts.swift").read_text()
tracker = (app / "Views/Entry/CaseTrackerCard.swift").read_text()
attributes = (root / "CaseLive/CaseAttributes.swift").read_text()
widget = (root / "CaseLive/CaseWidget.swift").read_text()
project = (root / "AnesPayTracker.xcodeproj/project.pbxproj").read_text()
invoice = (app / "Engine/InvoiceReminders.swift").read_text()
assert plistlib.loads((app / "App/Info.plist").read_bytes())["NSSupportsLiveActivities"]
assert "CaseLive.appex in Embed App Extensions" in project
assert "ActivityConfiguration(for: CaseAttributes.self)" in widget
assert "compactTrailing:" in widget and "style: .timer" in widget
assert "dismissalPolicy: .immediate" in alerts
assert "if try CaseTracker.startCase" in tracker and "notificationOccurred(.success)" in tracker
assert "CaseStatus(tab:" in (app / "App/ContentView.swift").read_text()
assert "runningCase" in alerts and 'accessibilityIdentifier("case.status")' in alerts
assert 'prefix = "running-case."' in alerts
assert "maximumPending = 60" in invoice
assert "for index in 0..<4" in alerts and "Double(index + 1) * 15 * 60" in alerts
assert "timeZone: utc, minute: parts.minute, second: parts.second" in alerts
assert "UNCalendarNotificationTrigger(dateMatching: match, repeats: true)" in alerts
assert "content.sound = .default" in alerts and "[.banner, .sound]" in alerts
for kind in ("PendingNotificationRequests", "DeliveredNotifications"):
    assert f"remove{kind}(withIdentifiers:" in alerts
    assert f"removeAll{kind}" not in alerts
assert alerts.count(".filter(obsolete)") == 2
for field in ("totalPay", "site.name", "employer.name", "baseAmount"):
    assert field not in alerts + attributes + widget
# Check all minute offsets including the rollover into the next hour.
for minute in range(60):
    slots = {(minute + 15 * step) % 60 for step in range(1, 5)}
    assert [m for m in range(1, 181) if (minute + m) % 60 in slots] == list(range(15, 181, 15))
print("Case alerts verifier passed.")
