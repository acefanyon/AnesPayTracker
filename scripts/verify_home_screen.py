#!/usr/bin/env python3
"""Static checks for the Home tab.

Home is a read-only summary. It must reuse existing pay logic (so it always
agrees with Pay Periods and the Paycheck Estimator report) and must never
modify data.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
HOME = (ROOT / "AnesPayTracker" / "Views" / "Home" / "HomeView.swift").read_text()
CONTENT = (ROOT / "AnesPayTracker" / "App" / "ContentView.swift").read_text()
STREAKS = (ROOT / "AnesPayTracker" / "Views" / "Review" / "StreakStatusView.swift").read_text()
PROJECT = (ROOT / "AnesPayTracker.xcodeproj" / "project.pbxproj").read_text()

tab_view = CONTENT.split("TabView(selection: $selectedTab)")[1].split(".overlay(")[0]
tab_tags = re.findall(r"\.tag\(AppTab\.(\w+)\)", tab_view)

periods = (ROOT / "AnesPayTracker/Views/Review/PayPeriodView.swift").read_text()
reports = (ROOT / "AnesPayTracker/Views/Report/ReportView.swift").read_text()
checks = {
    "The period picker names the employer being shown": 'Picker("Employer"' in periods and 'get: { selectedEmployer ?? employers.first }' in periods and 'FilterChip(' not in periods,
    "Changing report employer clears any hidden site": "onChange(of: selectedEmployer) { _, _ in selectedSite = nil }" in reports,
    "Today, Schedule and Admin are the only tabs": tab_tags == ["today", "schedule", "admin"] and "HomeView()" in tab_view,
    "The app should open on Home": "@State private var selectedTab: AppTab = .today" in CONTENT,
    "Admin routes and settings": all(token in CONTENT for token in ("PayPeriodView()", "ReportView(reportMode: mode)", "SettingsView()", "gearshape")),
    "Today chart sums saved shift totals": "default: 0] += shift.totalPay" in HOME and "(-6...0)" in HOME,
    "Streak details should be reachable from Home": "StreakStatusContent()" in HOME,
    "Streak details share the Today stack": "struct StreakStatusContent" in STREAKS and "struct StreakStatusView" not in STREAKS,
    "Next paycheck should use the same engine rows as the Paycheck Estimator": "StreakEngine.paycheckAggregationRows(for:" in HOME,
    "Work period and payday should come from the engine": (
        "StreakEngine.payPeriodBounds(containing:" in HOME and "StreakEngine.paycheckDate(for:" in HOME
    ),
    "Shift amounts should come from Shift.totalPay, not recomputed rates": (
        ".totalPay" in HOME and "baseAmount" not in HOME and "multiplier" not in HOME
    ),
    "Payday cards should require both paycheck anchors (same rule as the report)": (
        "if employer.hasPaycheckSchedule {" in HOME and "PayScheduleReminderRow(" in HOME
    ),
    "Missing pay-schedule setup should be a compact row that opens the employer editor": (
        "struct PayScheduleReminderRow" in HOME and "EmployerSetupWizard(mode: .edit, sourceEmployer: employer)" in HOME
    ),
    "No floating add button should cover tab content": (
        "AddShiftButton" not in CONTENT and ".overlay(alignment: .bottomTrailing)" not in CONTENT
    ),
    "Add Shift should be in the navigation bar of every shift-related tab": all(
        ".addShiftToolbarButton()" in (ROOT / "AnesPayTracker" / path).read_text()
        for path in [
            "Views/Home/HomeView.swift",
            "Views/Review/CalendarView.swift",

        ]
    ),
    "The work-period card should only show real (anchored or monthly) pay periods": (
        "if employer.hasReliablePayPeriods {\n                CurrentWorkPeriodCard(" in HOME
    ),
    "Home must be read-only": (
        "modelContext" not in HOME and ".delete(" not in HOME and ".insert(" not in HOME and ".save()" not in HOME
    ),
    "Home should show cents so amounts match reports exactly": "fractionLength(0)" not in HOME,
    "HomeView.swift should be compiled into the app target": "B019 /* Views/Home/HomeView.swift in Sources */," in PROJECT,
}

failed = [message for message, ok in checks.items() if not ok]
if failed:
    print("Home screen verifier failed:")
    for message in failed:
        print(f"- {message}")
    sys.exit(1)

print("Home screen verifier passed.")
