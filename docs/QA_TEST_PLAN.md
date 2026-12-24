# QA Test Plan

Last updated: 2026-10-01 (build 5)

Two layers:

1. **Automated checks** — run on every push by GitHub Actions (`.github/workflows/build.yml`) and locally with `for f in scripts/verify_*.py; do python3 "$f"; done`. Part A lists what they cover; Part B lists the functions that still need real, logic-executing tests.
2. **Manual simulator pass** — Part C. A scripted walk through every feature with test data whose correct totals are worked out in advance. Run it before every TestFlight/App Store upload.

The single most important rule across both: **the same money must show the same number everywhere** — Home, Pay Periods, the three Report modes, PDFs, and Shift Detail.

---

## Part A — What the automated checks cover today

The 17 `scripts/verify_*.py` scripts. All but one are *static* checks: they read the Swift source and confirm required code is present. They catch accidental deletions and regressions in wiring, but they do not run the app's logic.

| Area | Scripts |
|---|---|
| Pay formulas (Python re-implementation of the formulas, 10 worked cases) | `verify_pay_calculation_cases.py` |
| Paycheck anchors, payout schedules, estimator | `verify_paycheck_schedule_model.py`, `verify_paycheck_estimator_report.py`, `verify_bonus_payout_reports.py` |
| Streaks | `verify_streak_engine_slice3.py`, `verify_streak_ui_slice4.py`, `verify_single_active_streak_rule.py` |
| Shift entry, bonuses, on-call, copy/paste | `verify_bonus_entry_flow.py`, `verify_on_call_slice7.py`, `verify_copy_paste_slice6.py` |
| Calendar, pay periods | `verify_calendar_slice5.py`, `verify_slice9_payperiod_breakdown.py` |
| Employer editing, history snapshots | `verify_employer_editing_slice8.py` |
| TestFlight fixes, data safety, build number | `verify_testflight_seed_and_employer_edit.py`, `verify_testflight_ui_regressions.py`, `verify_remaining_finish_items.py` |
| Home tab | `verify_home_screen.py` |

CI also compiles the app for the iOS Simulator in both Release (what TestFlight ships) and Debug.

---

## Part B — Functions that should get real automated tests

These are the functions where a mistake changes someone's pay or loses data. Today they are only checked statically or by hand. Each should become an XCTest that runs the real Swift code (CI can run them on the simulator). In priority order:

1. **Pay formulas** — `Shift.basePay`, `Shift.bonusPay`, `Shift.onCallPay`, `Shift.totalPay`, `AppliedCustomBonus.totalAmount`
   - The 10 cases in `docs/PAY_CALCULATION_SAFETY_CHECKLIST.md`.
   - Prorating: per-day bonus with *Prorate for partial day* on → half day pays half; off → full amount.
   - On-call never prorates; streak bonus prorates by day fraction.
2. **Clock-in/out rounding** — `ClockTimeCalculator.ceilingQuarterHours`
   - 8:00 → 8.00; 8:01 → 8.25; 8:15 → 8.25; 8:16 → 8.50.
   - A shift that ends after midnight (clock-out earlier on the clock than clock-in).
3. **Pay periods and paydays** — `StreakEngine.payPeriodBounds(containing:employer:)`, `StreakEngine.paycheckDate(for:employer:)`
   - Oracle: work period Jun 7–20 paid Jun 26; next period paid Jul 10; prior period paid Jun 12.
   - Dates before the anchor; a period spanning New Year's stays one period; monthly cadence.
   - Employers *without* anchors fall back to a guessed (Jan-1-based biweekly) schedule; the UI flags those dates as estimated — see Fixed issue 2.
4. **Bonus payout schedules** — `BonusPayoutSchedule.payoutDate(for:)`
   - Monthly → last day of the following month.
   - Quarterly → Q1 Apr 30, Q2 Jul 31, Q3 Oct 31, Q4 Jan 31 (next year).
5. **Paycheck assignment** — `StreakEngine.paycheckAggregationRows(for:)`
   - Base and on-call land on the paycheck for the shift's period; each custom bonus and the streak bonus land on the paycheck for their payout date; zero amounts produce no row.
6. **Streaks** — `StreakEngine.recomputeStreaks(for:)`, `StreakEngine.progress(for:relativeTo:)`
   - Each window type (rolling days, calendar month, calendar quarter, pay period); the threshold shift; post-threshold per-day earning; only one active rule; totals recompute after a shift is edited or deleted.
7. **History safety** — editing a saved shift after its site's rate changed must keep the shift's original rate (fixed 2026-10-01; statically checked by `verify_history_and_pay_schedule_safety.py`).
8. **Migration defaults** — every required stored property added after its entity was created declares a default (`verify_model_migration_defaults.py`). Missing defaults made pre-June-1 development stores fail to open with "missing attribute values on mandatory destination attribute" (found 2026-10-01 in the simulator; fixed for build 5).
9. **Data safety** — `StoreSafety.backUpStoreIfNeeded()` copies the store once per build and keeps the last three; a store that can't be opened shows `StoreOpenFailedView` and deletes nothing; a store written by builds 1–4 opens in the current build with every record intact.
10. **Reconciliation invariant** — for any set of shifts, the sum of Pay Periods totals equals the sum of Paycheck Estimator rows (once every row's paycheck date has passed).

---

## Part C — Manual simulator pass

### Before you start

- **Fresh-install test (no sample data):** in Xcode choose **Product → Scheme → Edit Scheme… → Run → Build Configuration: Release**, then delete the app from the simulator (press and hold the icon → Remove App) and press ⌘R. Switch the setting back to **Debug** afterward. Debug runs always create the sample employer.
- **Simulator shortcuts:** ⌘S saves a screenshot to the Desktop; ⇧⌘A toggles light/dark mode; **Features → Toggle In-Call Status Bar** and **Device → Rotate** for layout checks.

### Test data

Create this employer in the setup wizard. The expected values below depend on it exactly.

- Employer **Test Group**, pay cadence **Biweekly**, default on-call amount **$250**
- Paycheck anchors: known pay-period end **Sun, Sep 27, 2026**; paycheck for that period **Fri, Oct 2, 2026**
- Site **Test Surgical** — per day, **$1,000**
- Site **Test Hospital** — per hour, **$150**
- Custom bonus **Holiday** — per day, **$250**, **Prorate for partial day: on**, paid **with shift**
- Streak rule — **Rolling Days**, **10 days in 14**, any bonus amount (set high on purpose so it doesn't trigger during this pass)
- One contact, any name

Then log these shifts:

| Date | Site | Entry | Expected total |
|---|---|---|---|
| Tue, Sep 22 | Test Surgical | Full day | **$1,000.00** |
| Thu, Sep 24 | Test Surgical | ½ day + Holiday | **$625.00** ($500 + $125 prorated) |
| Fri, Sep 25 | Test Hospital | Clock In/Out 7:00 AM → 3:01 PM | **$1,237.50** (rounds up to 8.25 hrs) |
| Tue, Sep 29 | Test Surgical | Full day + On-Call | **$1,250.00** |
| Wed, Sep 30 | Test Surgical | ½ day + On-Call | **$750.00** (on-call is not prorated) |

Pay periods produced by the anchors: **Sep 14–27 → paid Fri, Oct 2** and **Sep 28–Oct 11 → paid Fri, Oct 16**.

### Checklist

**C1. First launch (Release run)**
- [ ] No sample employer appears; the Welcome screen offers **Get Started**.
- [ ] The setup wizard opens and the employer above can be created.

**C2. Shift entry**
- [ ] **Regression (2026-10-01 crash):** open Add Shift with a Valley Anesthesia Partners site selected, then tap **Test Surgical**, then **Test Hospital**, then back to a Valley site. No crash; each employer's own bonuses appear and the other employer's disappear.
- [ ] In the setup wizard, add and delete a site, a streak rule and a bonus type, including deleting one while its name field is being edited. No crash.
- [ ] The **+** button in the top-right corner of Home, Calendar, Pay Periods and Report opens Add Shift; no floating button covers content on any tab.
- [ ] Each shift's preview total matches the table *before* saving, and Shift Detail shows the same total after saving.
- [ ] Clock In/Out shows 8.25 hours for 7:00 → 3:01.
- [ ] Copy a shift and paste it onto another day; the pasted shift has the same total. Delete the copy afterward.

**C3. Home tab** — values depend on the day you test:

| | Testing Oct 1–2 | Testing Oct 3–16 |
|---|---|---|
| This work period | Sep 28 – Oct 11, **$2,000.00** earned, 2 shifts, paid **Fri, Oct 16** | same |
| Next paycheck | **Fri, Oct 2 — $2,862.50**, for work Sep 14 – 27, includes **$125.00** in bonuses | **Fri, Oct 16 — $2,000.00**, for work Sep 28 – Oct 11, includes **$500.00** in bonuses |

- [ ] Values match the table above.
- [ ] Streaks card shows **5 of 10 days** (when testing on or before Oct 5; the 14-day window then starts dropping the Sep 22 shift); **Details** opens the full streak screen and Back returns to Home.
- [ ] Recent shifts lists the five shifts newest first; tapping one opens its detail.
- [ ] Turn off **Use paycheck calendar anchors** in the employer editor → Home hides both cards and shows a one-line **Set up pay schedule** reminder (tapping it opens the employer editor); Pay Periods shows **Pay period dates are estimated**; the editor shows an orange warning under the toggle. Turn it back on with the same dates.

**C4. Same numbers everywhere**
- [ ] **Pay Periods:** Sep 14–27 = **$2,862.50**; Sep 28–Oct 11 = **$2,000.00**.
- [ ] **Report → Earnings**, September: **$4,862.50**.
- [ ] **Report → Paycheck Estimator:** Oct 2 check = **$2,862.50**; Oct 16 check = **$2,000.00** — identical to Home.
- [ ] **Report → Bonus Payouts:** Holiday $125.00 and on-call $500.00 appear on the expected dates.
- [ ] Export each report as PDF: the totals in the PDF match the screen.

**C5. Editing and deleting**
- [ ] Edit the Sep 22 shift's notes only → total stays $1,000.00; Shift Detail shows an edit-history entry.
- [ ] Delete the Sep 30 shift → Home earned drops to $1,250.00, Pay Periods updates, Streaks shows one day fewer. Re-add it.

**C6. History safety**
- [ ] In Settings, change Test Surgical's rate to **$1,200**. Existing shifts still show their old totals.
- [ ] A *new* Test Surgical full-day shift totals **$1,200.00**. Delete it afterward.
- [ ] Edit the Sep 22 shift: the edit screen shows a lock note — *Paid at this shift's saved rate of $1,000.00/day* — and after changing only the notes the total is still **$1,000.00**. Set the rate back to $1,000.

**C7. Employer editing**
- [ ] **Open Full Employer Editor**, delete the contact, save, reopen → the contact stays deleted.
- [ ] In the editor, sites, streak rules and bonuses that existing shifts use cannot be deleted.
- [ ] **Create Versioned Copy** creates a second employer and leaves the original and its shifts unchanged.

**C8. Calendar**
- [ ] Month and week views both show all five shifts on the right days.
- [ ] Tapping a day shows its shifts; adding a shift from a day pre-fills that date.

**C9. Exports and integrations**
- [ ] Shift Detail → share as calendar file (.ics): the share sheet opens with an event for that date.
- [ ] Settings → Calendar Sync: turning it on asks for calendar permission; a new shift then appears in the simulator's Calendar app.
- [ ] PDF previews open and can be shared.

**C10. Data safety and persistence**
- [ ] Stop the app in Xcode (■) and run it again: every shift and setting is still there.
- [ ] Settings → About shows the real version and build, e.g. **1.1 (6)**, and Data Storage says **This device only**.
- [ ] **Upgrade test** — mirrors what happens on a tester's phone. First delete the app from the simulator so the test starts clean. Then in Terminal:
  ```
  git switch --detach f5531f6
  ```
  This checks out build 3 (the build testers had). Run in Xcode (⌘R) — it creates the old sample data — and add one shift of your own. Then return to the current code:
  ```
  git switch main
  ```
  Run again (⌘R). The shift is still there, and the store was copied aside first:
  ```
  open "$(xcrun simctl get_app_container booted com.anespay.tracker data)/Library/Application Support/StoreBackups"
  ```
  shows a `before-build-<N>` folder, where N is the build number being tested (for 1.1 (6), `before-build-6`). The folder is only created when the build opens data saved by an earlier build.

**C11. Display**
- [ ] Repeat Home, Add Shift and Calendar on an **iPhone SE (3rd generation)** simulator (smallest screen) and an **iPhone Pro Max**.
- [ ] Dark mode (⇧⌘A): all text readable.
- [ ] Largest text size (Xcode → Debug bar → Environment Overrides → Dynamic Type at the maximum): calendar day numbers don't truncate to "…"; no buttons overlap.
- [ ] Rotate to landscape: nothing is cut off.
- [ ] iPad simulator: the app launches and is usable.
- [ ] Mac Catalyst: choose **My Mac (Mac Catalyst)** and run; the app launches.

**C12. Case-time pay (build 7)**

Set up: create an employer **Case Group**, monthly cadence, anchors: pay-period end **Oct 31, 2026**, paycheck **Nov 15, 2026**. Turn on **Paid for case time only**. Add site **Case Center**, per hour, **$400**. Add a custom bonus **Recovery**, flat **$200**, prorate off.

- [ ] In the site step the site shows **Paid for case time only** switched on; a per-day site shows the "per-hour sites only" note instead.
- [ ] Add Shift at Case Center for a past day. Add four cases: 7:30–9:14, 9:40–11:05, 11:30–1:52 PM, 2:10–4:10 PM. Total shows **7 h 31 m** and the preview shows **$3,006.67**.
- [ ] Turn on Recovery: total **$3,206.67**. Save. Shift detail lists the four cases in order and the same totals.
- [ ] Edit the shift: change case 2 to start at 9:00. A red overlap message appears and Save is disabled. Set it back to 9:40 and save; edit history records the case change.
- [ ] Set a case's stop time one hour before its start: the row shows "next day" and an orange 12-hour warning. Fix it.
- [ ] Home shows a **Case tracker** card. Tap **Start Case**: a running timer appears. Tap **Stop Case** a minute later: today's shift shows 1 case, 1 m, **$6.67**. Start and stop again: case 2 is added.
- [ ] Open today's shift from the card, edit a time, save: Home totals update.
- [ ] Start a case, stop the app in Xcode, run again: the case is still running. Stop it.
- [ ] Edit the employer: turn on **Daily minimum hours**, 4. Existing shifts keep their totals. A new shift with one 30-minute case previews **$1,600.00** with a "Daily minimum applies" note.
- [ ] Edit the 30-minute shift: switch **Daily minimum applies** off. The preview drops to **$200.00**; save, and shift detail shows $200.00 with an edit-history entry. Edit again: the switch is still off. Switch it back on and save: **$1,600.00**.
- [ ] Turn **Paid for case time only** off for the employer: existing case shifts still show their cases and totals; a new shift at the site uses plain hours.
- [ ] Home's work-period card for Case Group shows the current month and **Paid Dec 15** for November; Report → Paycheck Estimator shows November work on the **Dec 15** check.
- [ ] Earnings report and its PDF show the case shift's time as "7h 31m".
- [ ] Existing employers (per-day, plain hourly, clock in/out) behave exactly as before.

**C13. Invoices (build 7)**

Uses the **Case Group** employer and the 7 h 31 m shift with Recovery from C12 (**$3,206.67**). Use made-up names and addresses.

- [ ] Report shows an **Invoices** row at the top. It opens an empty list with a **New Invoice** button.
- [ ] New Invoice: Case Group is preselected, the employer code is suggested (**CG**), and the shift list shows the C12 shifts with their site name and amounts. **Create** is disabled with an orange note until your name is entered.
- [ ] Enter a name and address under Your Details and a billing address. Each address has three lines (street, suite or unit, city/state/ZIP); leave the middle one empty for one of them. Set the invoice date to a known date: the invoice number reads **CG-MMDDYY** for that date.
- [ ] The due date is on and shows the payday for the last service date (Dec 15 for November work). Switch it off and on.
- [ ] Switch off every shift except the 7 h 31 m day: Days billed **1**, Total **$3,206.67**. **Preview PDF** shows your details, the employer's, the date with **Case Center** beside it, four lines "Anesthesia services, case 1…4" in time order with times, "Anesthesia time: 7 h 31 m at $400.00/hr" **$3,006.67**, Recovery **$200.00**, Day total and Total due **$3,206.67**.
- [ ] Tap **Create**: the invoice opens. **View / Share PDF** shows the same PDF with each address on separate lines and no blank line for the empty field. The bar has **Done** and a share button whose sheet offers Print and Save to Files (and Mail and Messages on a phone). The Earnings report's PDF preview has the same two buttons.
- [ ] Back in the list the invoice shows its number, dates and total. Stop the app in Xcode and run again: it is still there.
- [ ] **Persistence check (reported 2026-11-15: a new shift seemed to be missing after the Simulator was quit, while its invoice remained; not reproduced on re-check).** Add a new shift, note its date and site, create an invoice that includes it, then quit the whole Simulator app. Reopen it and launch the app: the shift is on the Calendar on that date, and the invoice opens with no orange "Shifts changed since" note. If the shift is missing, record how it was created (the + button or Start Case), its site, and whether the invoice shows the orange note.
- [ ] New Invoice again with the same invoice date: the number ends in **-2**; the invoiced day is greyed out with "Already on invoice …". Your details and the employer code are remembered. Cancel.
- [ ] Edit the invoiced shift (change a case time). Open the invoice: an orange "Shifts changed since" note names the day; the amounts and PDF are unchanged.
- [ ] Start a case from Home and leave it running. New Invoice including today: Create is disabled with "A case is still running…". Stop the case.
- [ ] A day billed at the daily minimum (the 30-minute shift from C12) lists actual 30 m at $400/hr ($200), followed by a $1,400 guarantee adjustment and **$1,600.00** day total.
- [ ] Add a second per-hour site **Case Annex** to Case Group and log a shift there in the same dates. New Invoice lists shifts from both sites; the PDF shows each day with its own site name, and the invoice's Details show both under **Locations**.
- [ ] Create an invoice for a per-day employer: each day shows "Anesthesia services: Full day at …/day" with no case lines; a streak bonus on a shift is not included in the total.
- [ ] Delete an invoice (confirmation appears): it leaves the list, its shifts are untouched and can be selected on a new invoice.
- [ ] An invoice covering 20 or more days produces a multi-page PDF with a page number on each page and no row cut in half.

**C14. Invoice reminders and payment tracking (phase 3)**

Automated: `AnesPayTrackerUITests/InvoiceRemindersUITests.swift` covers the Home due card and prefilled invoice, the schedule options and turning reminders off, payment tracking (Unpaid/Overdue, marking paid, still paid after reopening) and that every tab opens. Its made-up data differs from the steps below; the items it can't check (notification prompts and delivery, the notifications-off note) still need a manual pass.

Uses **Case Group** from C12 and C13. Notifications can be tested in the Simulator: to see one quickly, set the Mac's clock or wait for 9 AM, or check Settings → Notifications → AnesPay shows the app.

- [ ] Settings shows **Invoices → Reminders & Payments**. Every employer is listed as **Off**; **Track invoice payments** is off.
- [ ] Open Case Group, set **Remind me to invoice** to **Every 2 weeks**. iOS asks to allow notifications; allow. **A period ends on** and **Remind about shifts from** (today) appear, with the current period's dates.
- [ ] Set **A period ends on** to the Saturday before last and **Remind about shifts from** to four weeks ago. Make sure Case Group has a shift in the last finished two-week period that isn't on an invoice (add one if needed).
- [ ] Home shows an orange **Invoice due** card for Case Group with that period, the shift count and total. Tap **Create**: the form opens with Case Group and exactly those dates. Create the invoice: it opens in the invoice list, and the Home card is gone.
- [ ] Set the schedule to **Twice a month**, then **Every month**: the current period updates. **Each pay period** appears only for employers whose pay dates are set up.
- [ ] Set **Remind about shifts from** to today: the due card disappears (older shifts are left out).
- [ ] Turn **Remind me to invoice** off: no Home card, and no Case Group reminders.
- [ ] Turn **Track invoice payments** on with invoices already made: it asks **Mark existing invoices as paid?** Choose **Leave Them Unpaid**. The invoice list shows **Unpaid** (or **Overdue** past its due date) under each invoice; Home shows "N invoices not paid yet" with the total, which opens the list.
- [ ] Open an invoice: a **Payment** card with a **Paid** switch. Switch it on: it shows **Paid** with today's date and a **Paid on** date you can change. Back in the list it shows **Paid** with that date. Stop and rerun the app: still paid.
- [ ] Switch **Paid** off again: back to Unpaid.
- [ ] Turn tracking off: the badges, the Payment card and the Home unpaid card all disappear; paid dates are kept and come back when it's turned on again.
- [ ] Turn tracking on again and choose **Mark N as Paid Today**: every invoice shows Paid.
- [ ] In the iPhone's Settings → Notifications → AnesPay, turn notifications off. Back in the app's Reminders & Payments: a note says notifications are off, with **Open Notification Settings**. Home still shows due invoices. Turn notifications back on.
- [ ] Existing data: shifts, pay periods, reports and invoices from before look exactly as they did.


**C15. Conditional guarantees and additional invoice fees (2026-12-23)**

Use a made-up employer, $400/hour case-time site, 5-hour minimum and conditional guarantee above 8 hours to 10 hours.

- [ ] Set up the employer, edit it, and confirm the threshold and target are preserved. A shift logged before enabling the rule remains unchanged.
- [ ] New shifts with 3h45m, exactly 5h, exactly 8h, 8h1m, 9h15m, exactly 10h and 10h1m of actual case time earn $2,000, $2,000, $3,200, $4,000, $4,000, $4,000 and $4,006.67 respectively. Gaps between cases and running cases do not count.
- [ ] Turn off just the conditional guarantee on the 8h1m shift; pay drops to $3,206.67. Save and reopen; the override persists. Change employer settings and verify previously saved shifts, including case-tracker shifts, retain their rules.
- [ ] Create an invoice including 3h45m and 9h15m shifts. Preview and saved PDF show the original cases, actual case charges ($1,500/$3,700), separate adjustments ($500/$300), and day totals ($2,000/$4,000).
- [ ] Add named $250 fee to the first shift, and named $150 fee to the entire invoice. First day totals $2,250; grand total $6,400. No duplicate charge for pre-existing shift bonuses. Add/remove multiple draft fees; blank, zero, negative, invalid amounts, and fees assigned to excluded shifts block creation.
- [ ] Verify saved PDF and detail display both fees, then reopen the app and compare. Changing the underlying shifts does not change saved invoice fees or totals. Old invoices do not falsely show "Shifts changed since" solely because the guarantee display was changed.
- [ ] Report → Earnings and PDF show extra $400 exactly once, with dated fee attributed to shift date/site and undated fee to period end. Select that site to show only the $250; select another employer to show neither. Test a fees-only invoice and an earnings range containing only its fee.
- [ ] Delete the invoice; confirmation explains fees are removed from reports. The shifts remain intact; create a new invoice and reenter charges.
- [ ] Test Dynamic Type, Dark Mode, VoiceOver, and PDF page breaks for a long list of fees.

---

## Fixed issues (found while writing this plan, fixed 2026-10-01 for build 5)

1. **Editing a saved shift repriced it to the site's current rate.** `AddShiftView` sets `shift.baseAmount = site.baseAmount` on every save, including edits. After a site's rate changes in Settings, editing any old shift — even just its notes — silently changes its pay. This violated the history-safety rule in `AGENTS.md`. **Fixed:** an edited shift keeps its own `baseAmount` unless it moves to another site or the site's pay unit changes; the edit screen says which rate applies, and rate changes are recorded in edit history.
2. **Employers without paycheck anchors got guessed pay periods shown as fact.** The biweekly and custom fallbacks count from January 1 of each year, so the dates are almost always off and a period spanning New Year's splits in two. **Fixed:** `Employer.hasReliablePayPeriods` (monthly, or a known period end date) gates Home's work-period card; Pay Periods labels guessed dates as estimated; setup warns clearly when the anchors are off. The fallback math itself is unchanged, so existing data and reports are not affected.

## C16 — Running case feedback

- On a physical iPhone, start a case on Today. Confirm a success haptic, a top row with the case number and ticking elapsed time, and a Live Activity on the Lock Screen and supported Dynamic Island. Check that neither pay nor site details appear. Tap the row from Schedule or Admin to return to Today.
- Allow notifications. Check a foreground chime at 15 minutes and a locked-screen reminder at 30 minutes. Reopen between alerts and confirm the cadence stays anchored to the start. Stop, then verify the Live Activity and pending reminders clear. Repeat with a manually entered stop time or a deleted shift. Invoice reminders must remain.
- Deny notifications and start again. Confirm the timer still runs, the app offers a Settings link and the shift can still be stopped. Check with Live Activities disabled too.
- A draft started in Add Shift gets haptic feedback immediately. System tracking begins when the shift is saved. Canceling an unsaved draft must not schedule reminders.
