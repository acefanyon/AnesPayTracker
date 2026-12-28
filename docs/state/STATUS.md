# AnesPayTracker Status

Last updated: 2026-12-28

## 2026-12-28 update (1.1 semi-monthly candidate)

- New opt-in Semi-monthly employer cadence: 1st–14th paid on the 15th, 15th–month end paid on the next 1st. No anchor dates needed; calendar dates, including weekends and holidays. Existing saved shifts, frozen invoice amounts and existing employer cadences are retained. Changing an existing employer’s cadence changes reporting windows; use a versioned employer copy if a new contract should apply forward only.
- Source version 1.1, build 13. This is the production-bundle candidate, separate from the 1.2 Watch lab. The Watch target/receipt entity are not included. StoreSafety still backs up the database before opening a new build and fails closed.
- Local static verifiers and all Swift pay-math tests passed. Xcode 27.2 / iPhone 17 (iOS 27.2): version 1.1 (13), existing fictional employer retained Biweekly and previous $2,700 recent-shift total. New fictional employer/site saved as Semi-monthly; $1,000 Dec 28 shift computed Dec 15–31 and Jan 1 payday, and both survived relaunch. Distribution requires confirmation of a current phone backup and release validation.



## 2026-12-23 update (running case alerts)

- Start Case confirms a saved start with a success haptic. A case number and elapsed timer stay above all tabs. Tapping the timer or the Live Activity selects Today. The Live Activity extension uses only the case ID, ordinal and start time. Before the next archive verify provisioning for com.anespay.tracker.CaseLive.
- Four repeating local requests cover the 15-minute intervals using the four remaining slots alongside the invoice scheduler. The saved running case drives cleanup and recovery. Time is captured to the second for the display and truncated to the minute for pay as before. The iOS Live Activity time limit does not stop reminders.
- Simulator check passed for start, tab switching, returning by the timer and stop. Observed one Live Activity and four requests with 15-minute spacing during the case, then none. Physical iPhone checks are in C16.

## 2026-12-23 update (navigation redesign)

- Today replaces Home. Its seven-day chart includes today and the previous six local calendar days. It sums saved shift totals, including bonuses, without invoice-only fees. The Earnings report remains the place to include fees.
- Schedule replaces Calendar. Tap any open day to log a shift or a worked day to inspect it. At accessibility text sizes, use the date list instead of a seven-column grid.
- Admin opens invoices, pay periods and the three reports directly. The gear on each tab opens Settings. Older QA instructions referring to Home, Calendar, Report or the Settings tab use these new paths.
- To demo, choose Presentation in Xcode, select an iPhone simulator and Run. This Debug scheme creates fictional shifts and an invoice in memory on each launch. Use the standard AnesPayTracker scheme for persistence testing. Preferences still belong to the installed app, so use a simulator, not a tester’s phone.
- The first complete local pass on iPhone 17 Pro (iOS 26.5) passed all six UI tests. Screenshot review found a clipped weekday axis and awkward wrapping in the largest size. The follow-up replaces the chart at accessibility sizes with expandable daily amounts, gives the period heading its own line and forces dark appearance for that test.
- Review before release: check VoiceOver navigation, dark appearance, the largest Dynamic Type sizes and PDFs. The older App Store screenshots predate this design.

## 2026-12-23 update (contract guarantees and invoice fees)

- Added employer-specific conditional case-time guarantees (exclusive threshold, target hours), frozen on new shifts with a per-shift override. Existing minimum remains separate; invoice shows cases, actual charge and guarantee adjustment. Existing invoice snapshots retain original contents.
- Added named extra fees on a selected invoice day or the entire invoice, included once in Earnings (screen and PDF). Undated fees are attributed to the period end; no change to paycheck estimation. Deleting invoice removes its additional fees from earnings, not shifts.
- Local 26 Python verifiers and Swift pay-math tests passed. Local Xcode compile attempt blocked by sandbox restrictions on Swift macro plugins / simulator services; GitHub Actions compile and UI QA still required. See C15 in QA plan.

## 2026-11-19 update (automated UI tests)

- Added automated UI tests: a UI test target (`AnesPayTrackerUITests`), a shared scheme, a Debug-only test launch mode with made-up data (`App/UITestSupport.swift`), and the **UI Tests** GitHub workflow, which uploads a summary and screenshots. The first suite covers QA section C14. See "Automated UI tests" in `AGENTS.md`.
- First passing run 2026-11-19: 4 of 4 C14 tests pass. Getting there found one real app issue, now fixed: turning payment tracking on showed the "mark existing invoices paid?" question and the notification prompt at once, and its Cancel-style choice can be hidden on newer iOS. The UI Tests workflow runs automatically only when the UI test files change; otherwise start it by hand.

## 2026-11-19 update (phase 3, not yet tested)

- Phase 3 built on `claude/app-ui-ux-review-pt0vu6`: per-employer invoice reminders (Home "Invoice due" card and weekly notifications until the invoice is created) and optional app-wide payment tracking (Paid switch, weekly reminders for unpaid invoices). New optional fields `Employer.invoiceCadence`, `invoicePeriodEndAnchor`, `invoiceRemindersStartDate` and `Invoice.paidOn` (lightweight-migration safe). Details in the plan; verifier `scripts/verify_invoice_reminders.py`.
- Not yet tested in the simulator. Run section C14 of `docs/QA_TEST_PLAN.md` before the next upload. Source build number is now 8 (7 is uploaded).

## 2026-11-16 update

- Interface work now follows Apple's current Human Interface Guidelines and App Store Review Guidelines (`AGENTS.md`). The next major version is a UI overhaul built to those guidelines; see "App structure" in `docs/CASE_TIME_AND_INVOICING_PLAN.md`.

## 2026-11-15 update

- `main` holds everything below. Build 7 (case-time pay and invoices) was archived and uploaded to App Store Connect on 2026-11-15; check App Store Connect for the build number it was given. Installed on Jason's phone on 2026-11-15 with existing data intact. Not yet on the primary tester's phone: back it up before she updates.
- The signing team is now committed in the project file, and Xcode re-sorted the file's entries (no functional change).

## 2026-11-14 update (case-time pay and invoices, build 7)

- New feature work is specified in `docs/CASE_TIME_AND_INVOICING_PLAN.md`. Phase 1 (case-time pay) and phase 2 (invoices) are built and ship together in build 7; phase 3 (invoice tracking) is next.
- Phase 2: Report → Invoices creates one PDF invoice per employer for a date range, across all of its sites, numbered from the employer code and invoice date like `EN-041326`. Each day names its site and lists its cases with times, charges and a day total. A created invoice is a frozen copy; deleting one never touches shifts. New `Invoice` entity plus optional `invoiceCode` / billing fields on the employer (lightweight-migration safe). Verifier: `scripts/verify_invoices.py`.
- The daily minimum can be switched off on a single shift (Add/Edit Shift → **Daily minimum applies**); it is on by default. There is no separate full-day minimum.
- Phase 1: employers can be "paid for case time only" with an optional daily minimum; shifts at their per-hour sites are a list of cases paid by the minute; Home has a Start/Stop Case card. See the plan for files and rules.
- Behavior change for existing data: monthly employers with both paycheck anchors now get the payday the anchors describe (previously one month late). Other cadences are unchanged.
- CI now also compiles and runs `scripts/swift_tests/pay_math` (the app's real pay math). Source build number is 7.
- 2026-11-15: C12 and C13 passed in the simulator. Fixed afterwards: invoice addresses are entered as three lines; PDF previews (invoice and reports) have Done and a share button with Print; Add Shift now reports a failed save instead of closing as if it worked.
- In that run a newly added shift appeared to be missing after the whole Simulator was quit and reopened, while the invoice that billed it remained. On re-checking the same day the shift was there, and no code path was found that deletes shifts at launch or when invoicing. Treated as not reproduced; the persistence check stays in C13. If it is ever seen again, record whether the invoice shows the orange "Shifts changed since" note.

## 2026-11-14 update

- `main` is the working branch and matches what shipped as TestFlight 1.1 (6) (installed on both testers' phones 2026-10-02). It was fast-forwarded from the old May snapshot to the former `hermes/initial-mac-plan` branch, with no history lost; `hermes/initial-mac-plan` is kept only so older clones can still pull.
- GitHub is the source of truth for every computer and agent; see "Source of truth and syncing" in `AGENTS.md`. `CLAUDE.md` only points to `AGENTS.md`.

## 2026-10-01 update

- Build numbers: Xcode Organizer's "Manage Version and Build Number" option auto-assigns the next unused number on upload, so App Store Connect numbers can be ahead of the source. The source with build 4 (data safety) was uploaded on 2026-09-30 and appears in TestFlight as **1.1 (5)**; Jason's phone runs it with real Envision/Banner data intact. The source is now set to **1.1 (6)** for the next upload (Home tab and fixes below). Always compare against App Store Connect's TestFlight build list, not the source number.

- The TestFlight tester has real pay data that exists only on her phone (the iCloud capability is not enabled). Treat her store as irreplaceable.
- Build 4 (data safety): launch never deletes data. The legacy sample-data cleanup was removed, the "delete the store and start fresh" migration fallback was replaced with an error screen, and the store files are copied to `Application Support/StoreBackups/before-build-<N>` (last 3 kept) before each new build opens them. Sample data is only inserted in DEBUG builds.
- Build 5 (Home tab): new first tab showing the current work period (earned so far, payday), the next paycheck (from `StreakEngine.paycheckAggregationRows`, same as the Paycheck Estimator), streak progress and recent shifts. Home replaces the Streaks tab, whose content (`StreakStatusContent`) is linked from Home. Verifier: `scripts/verify_home_screen.py`.
- CI: `.github/workflows/build.yml` runs every `scripts/verify_*.py` and builds Release and Debug for the iOS Simulator on pushes to `main`, `hermes/**` and `claude/**`.
- Build 5 also fixes: (1) editing a saved shift no longer reprices it to the site's current rate; (2) employers without a known pay-period end date no longer have guessed pay-period dates presented as fact (Home hides the work-period card, Pay Periods shows an "estimated" warning, setup warns). Verifier: `scripts/verify_history_and_pay_schedule_safety.py`.
- Layout: the floating Add Shift button was replaced by a **+** in the navigation bar of Home, Calendar, Pay Periods and Report (`addShiftToolbarButton()`), and the 180pt bottom spacers it required were removed. Home's pay-schedule setup prompt is now a compact row that opens the employer editor.
- Crash fix (found by the 2026-10-01 manual QA run): Add Shift crashed with "Index out of range" when switching to a site from another employer, because the bonus list used index-based `ForEach($customBonuses)` bindings while the list shrank. Present in every TestFlight build since 1.0 (1). Fixed with an ID-based `Binding.element(_:)` helper (`ContentView.swift`), also applied to the four wizard lists. Verifier: `scripts/verify_list_binding_safety.py`. The QA run must be repeated from C2.
- Test plan: `docs/QA_TEST_PLAN.md`.
- Build 5 adds declaration-level defaults to eight required model properties that were added after their entities were created (e.g. `Employer.defaultOnCallAmount`). Without them, stores from before June 1 failed to migrate; TestFlight stores (June 11+) were never affected. Verifier: `scripts/verify_model_migration_defaults.py`.
- The old sample employer still exists on the tester's phone. Do not delete it (or its sites, which cascade to shifts) until she confirms no real shifts are attached.

## TL;DR (2026-06-28)

AnesPayTracker is code-complete for the current feature set and is in TestFlight feedback iteration.

Current live verification from this resumption pass:

- TestFlight paycheck-calendar correction implemented: employer setup now asks for a known pay-period end date plus the actual paycheck date for that same period, instead of a whole-pay-period delay stepper.
- Oracle case added and passing: June 7–20 work period paid on June 26; next period pays July 10; prior period pays June 12.
- 14/14 `scripts/verify_*.py` scripts passed.
- Generic iOS compile succeeded with signing disabled.
- Build number incremented to `2` for the next TestFlight upload.

## Git state at resumption

Branch:

```text
hermes/initial-mac-plan
```

Remote status observed:

```text
ahead of origin/hermes/initial-mac-plan by 13 commits
```

Working tree before this documentation pass:

```text
?? build/
```

`build/` is local generated/archive output and should not be committed.

## Latest relevant commits observed

```text
c1b61ff chore: add screenshots/ to .gitignore
5392b5e docs: add App Store listing draft — names, description, keywords
b775f12 fix: quarterly payout is last day of month after quarter, not next quarter
b8d5495 fix: payout date defaults to last check of following period, not first
f61686c fix: restore stable BonusPayoutSchedule raw values, fix nil ID collision in calendar grid
287430b feat: add aggregation+payout descriptions to bonus/streak setup, improve earnings verbiage
42fcd07 fix: handle CoreData migration failure gracefully, add default for proratesPartialDay
1d3c1f7 feat: add week view toggle to calendar
```

## Feature status

Completed from prior work:

- Employer/site setup and editing
- Per-day, partial-day, and hourly shift pay
- Custom bonus types with flat/per-day and hourly units
- Bonus payout schedule labels and explanatory copy
- Streak rules and streak bonus reporting
- Single active streak safety rule
- On-call bonus support
- Quarter-hour ceiling rounding via clock-in/out entry
- Calendar month/week views
- Pay period breakdowns and employer filtering
- Earnings report with earned-period breakdowns
- Bonus payout report with bonus-type and payout-schedule breakdowns
- Paycheck Estimator mode with paycheck aggregation rows
- PDF export for earnings, bonus payouts, and paycheck estimator
- Quick Look PDF preview path for safer on-device viewing
- `.ics` file export from Shift Detail plus existing calendar sync path
- App Store listing draft
- App Store screenshots under `screenshots/appstore/`

## Current external/manual release blockers

These are outside normal source-code verification:

1. App Store Connect / TestFlight status check
   - App record and iOS archive/upload path were working as of the last release pass.
   - Previous saved state: version 1.0 uploaded to Apple, export compliance answered, and external TestFlight review was `Waiting for Review`.
   - Hermes could not inspect live review status in this session without App Store Connect authentication.

2. Tester install / real-device QA
   - If TestFlight review has cleared, invite/install for the intended tester set and run the manual real-device pass for scrolling, PDF preview/share, `.ics` export/share, clock-in/out entry, and paycheck estimator readability.

3. Provisioning / signed build maintenance for future uploads
   - Unsigned generic iOS compile succeeds.
   - Prior signed CLI generic build failed with `No profiles for 'com.anespay.tracker' were found`; Xcode Organizer upload was later proven working.
   - For future uploads, prefer Xcode Organizer/automatic signing or rerun CLI signing only after confirming App Store Connect credentials/provisioning setup.

Resolved since the older checklist:

- App icon asset now exists at `AnesPayTracker/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`.

## Verification commands last run

Verifiers:

```bash
for f in scripts/verify_*.py; do python3 "$f"; done
```

Result: all 14 passed on 2026-06-28.

Generic iOS compile without signing:

```bash
xcodebuild -project AnesPayTracker.xcodeproj \
  -scheme AnesPayTracker \
  -destination 'generic/platform=iOS' \
  build CODE_SIGNING_ALLOWED=NO
```

Result: `BUILD SUCCEEDED` on 2026-06-28.

Older retained verification from previous full release pass:

Simulator build:

```bash
xcodebuild -project AnesPayTracker.xcodeproj \
  -scheme AnesPayTracker \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  build CODE_SIGNING_ALLOWED=NO
```

Result: `BUILD SUCCEEDED`.

Mac Catalyst build:

```bash
xcodebuild -project AnesPayTracker.xcodeproj \
  -scheme AnesPayTracker \
  -destination 'platform=macOS,variant=Mac Catalyst' \
  build CODE_SIGNING_ALLOWED=NO
```

Result: `BUILD SUCCEEDED`.

Generic iOS compile without signing:

```bash
xcodebuild -project AnesPayTracker.xcodeproj \
  -scheme AnesPayTracker \
  -destination 'generic/platform=iOS' \
  build CODE_SIGNING_ALLOWED=NO
```

Result: `BUILD SUCCEEDED`.

Signed generic iOS build:

```bash
xcodebuild -project AnesPayTracker.xcodeproj \
  -scheme AnesPayTracker \
  -destination 'generic/platform=iOS' \
  build
```

Result: failed due to missing provisioning profile for `com.anespay.tracker`.

## Recommended next slice

Best next low-risk work:

1. Have the user check App Store Connect → AnesPayTracker → TestFlight for the live external review status.
2. If approved, install via TestFlight on the target phone(s) and run the real-device smoke checklist in `docs/PRIVATE_TESTFLIGHT_CHECKLIST.md`.
3. If rejected or still waiting, capture Apple’s exact status/reviewer message before changing code.
4. For the next upload, increment the build number and use Xcode Organizer/automatic signing, since that path already succeeded once.

Best next user/manual step:

- Open App Store Connect and confirm whether external TestFlight review for version 1.0/build 1 is approved, rejected, or still waiting.
- If approved, send/install the TestFlight invite and run the first real-device QA pass.
