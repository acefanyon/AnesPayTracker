# Case-Time Pay and Invoicing Plan

Started 2026-11-14. Owner: Jason. Primary user: his wife, who has a new employer that pays by the hour for case time only and needs invoices.

Do not put real names, addresses, phone numbers or employer names in this repository. Examples below use made-up amounts.

## Rules (decided)

Source: the employer agreement, as read by Jason on 2026-11-14.

1. **Case time.** The employer pays an hourly rate for time spent providing anesthesia, not for time between cases.
   - A shift is a list of cases, each with a start and stop time.
   - Each case counts whole minutes (seconds are dropped). A case still running counts nothing.
   - The day's minutes are added up. Base pay = rate × minutes ÷ 60, rounded to the nearest cent.
   - Example: 7 h 31 m at $400/hr = $3,006.67.
   - Confirmed by the user 2026-11-14: exact minutes, no rounding to quarter or half hours.
2. **Employer-level setting.** "Paid for case time only" is set on the employer and applies to all of its per-hour sites. A site can turn it off.
3. **Flat add-ons.** Extra duties (for example staying to recover the last patient) are flat fees the user marks herself. These are the existing custom bonus types: flat, not prorated, paid with the shift.
4. **Daily minimum (optional).** An employer can guarantee a minimum number of paid hours on a light day. Off unless set. Confirmed by the employer 2026-11-14: the minimum for a half day is $2,000, which at $400/hr is entered as **5 hours**. Clarified 2026-11-14: there is no separate full-day minimum. The half-day minimum is the floor for a day scheduled as a full day that ends early. The app has one minimum per employer; it applies to each new shift by default and can be switched off on a single shift it doesn't cover (**Daily minimum applies** in Add/Edit Shift). A shift saved without the minimum stays without it.
5. **Pay timing.** Paid by the 15th of each month for the prior month: monthly cadence, period-end anchor on a month end, paycheck anchor on the following 15th. The user's other employers pay every two weeks, so the monthly payday fix does not change their paydays.
6. **History safety.** A shift keeps how it was saved (cases or plain hours), its rate and its minimum. Changing employer settings never changes past shifts.
7. **Privacy.** Cases store times only. No patient information anywhere, including invoices.

## Phase 1 — case-time pay (built 2026-11-14, build 7)

- `Engine/CaseTimeCalculator.swift`: `ShiftCase` and all case-time math (Foundation only).
- `Engine/PaycheckDateMath.swift`: monthly payday from the two anchors. This fixed monthly employers with anchors, whose paydays were a month late.
- `Employer.paysCaseTimeOnly`, `Employer.dailyMinimumHours`, `Site.optsOutOfCaseTime`, `Shift.cases`, `Shift.guaranteedMinimumHours`.
- `Views/Entry/CaseTimeEntry.swift`: case list in Add/Edit Shift (type times, correct them, Start Now / Stop Now).
- `Views/Entry/CaseTrackerCard.swift`: Start Case / Stop Case on Home.
- Shift detail lists the cases; reports, PDFs and calendar exports show paid time as "7 h 31 m".
- Checks: `scripts/verify_case_time_pay.py`, and `scripts/swift_tests/pay_math` (runs the real Swift math in CI).

Known limits:
- The daily minimum is applied per shift. Two shifts on one day for the same employer would each get it.
- A case that runs past midnight stays on the shift's start day.

## Phase 2 — invoices (built, build 7, not yet tested on a phone)

Where: Report tab → **Invoices**.

Rules:
- One PDF invoice per employer for a date range (she submits one every two weeks), covering all of that employer's sites. Any employer can be invoiced, not only case-time ones.
- The top shows the user's name, address, phone and email (kept in app settings on the device); "Invoice for" shows the employer's billing name and address.
- Each day names its site, then lists its cases in clock order as "Anesthesia services, case 1" with start and stop times and duration, then its charges (anesthesia time at the rate, on-call, each add-on such as a recovery fee) and a day total. A day raised to the daily minimum says so and shows the time worked.
- Streak bonuses are not invoiced: they are paid on their own schedule.
- Invoice number: two-character employer code and the date the invoice is made, as MMDDYY, for example `EN-041326`. The code is suggested from the employer's name, editable, and saved on the employer. If the number is already used, `-2`, `-3` … is added. (Decided 2026-11-14; an earlier draft also had a site code.)
- The due date is optional. When the employer's paycheck anchors are set it defaults to the payday for the last service date.
- A shift can be on only one invoice. A day with a running case cannot be invoiced. A day with nothing to bill is skipped.
- A created invoice is a frozen copy (`Invoice.snapshotData`, money in whole cents). Editing or deleting its shifts later does not change it; the invoice screen flags that they changed. To bill new amounts, delete the invoice and create it again.
- Deleting an invoice never touches shifts; they can be invoiced again.
- No patient information: case lines hold a generic label and times only.

Code: `Engine/InvoiceMath.swift` (numbering, cents, frozen content; Foundation only, run by `scripts/swift_tests/pay_math`), `Engine/InvoiceBuilder.swift` (shift → invoice day), `Views/Report/InvoicePDFGenerator.swift`, `Views/Invoices/`. Verifier: `scripts/verify_invoices.py`. Manual tests: section C13 of `docs/QA_TEST_PLAN.md`.

Open questions: payment-terms wording; whether the app should suggest the two-week invoice period automatically (today it defaults to everything not yet invoiced since the start of last month).

## Phase 3 — invoice reminders and payment tracking (built, not yet tested)

Asked for 2026-11-19. The primary user needs a reminder to produce each invoice; she won't use the app to track payments, but others may, so that part is optional.

Where: Settings → Invoices → **Reminders & Payments**; Home; the invoice list and invoice screen.

Invoice reminders (per employer, off by default):
- Schedule: every week or every 2 weeks (from one known period end date), twice a month (1st–15th, 16th–end), every month, or the employer's own pay periods (offered only when those are real dates). Invoice schedule and pay cadence are separate settings: the primary user's case-time employer pays monthly but is invoiced every 2 weeks.
- A finished period with worked shifts that have something to bill and aren't on an invoice is **due**. Home shows an "Invoice due" card with **Create**, which opens the new-invoice form with that employer and those dates filled in.
- Notification at 9 AM the day after the period ends, then weekly until an invoice is created.
- Reminders cover shifts from the period containing "Remind about shifts from" (set to the day reminders are turned on), so they don't flag work invoiced elsewhere before.

Payment tracking (one app-wide switch, off by default):
- Each invoice gets a **Paid** switch and paid date; the list shows Paid, Unpaid or Overdue (past its due date). Home shows a card when invoices are unpaid.
- Unpaid invoices are reminded weekly at 9 AM, starting on the due date, or a week after the invoice date if there isn't one.
- Turning tracking on with existing invoices offers to mark them paid today, so old invoices don't start sending reminders.

Notifications:
- Local notifications only. They can't check anything when they fire, so the app rebuilds its pending set whenever it opens or goes to the background, and after reminder or payment changes. At most 6 per item and 60 in total (iOS allows 64). If the app isn't opened for about six weeks, reminders stop until it is.
- Permission is asked only when a reminder or payment tracking is turned on. If notifications are off, Settings says so and Home still shows what's due.
- Notifications name the employer or invoice number and the dates, never amounts, because they appear on the Lock Screen.

Code: `Engine/InvoiceScheduleMath.swift` (periods and reminder dates; Foundation only, run by `scripts/swift_tests/pay_math`), `Engine/InvoiceReminders.swift` (what's due; notification scheduling), `Views/Invoices/InvoiceSettingsView.swift`, `Views/Invoices/InvoiceHomeCards.swift`. Verifier: `scripts/verify_invoice_reminders.py`. Manual tests: section C14 of `docs/QA_TEST_PLAN.md`.

Possible later: sent status, partial payments, an accounts-receivable summary, a choice of reminder time.

## Phase 4 — reports and year-end

Per-employer and productivity reports (days, cases, case hours, add-ons, earnings per hour) as PDF and CSV. Year-end income summary by employer and quarter for an accountant. The app does not produce official tax forms.

## Phase 5 — Apple Watch and Lock Screen

Start/end shift and start/stop case from the Watch and the iPhone Lock Screen, built on `CaseTracker`.

## App structure: the next major version (direction, not yet built)

The next major version is a UI overhaul, organised by how often each function is used: Today (start/stop, today's entry, earnings), Schedule (calendar), Admin (pay periods, invoices, reports, exports), with setup behind a gear icon. New features are placed where they will live after the tabs are merged.

Goal set by Jason on 2026-11-16: the overhaul is built to Apple's current Human Interface Guidelines and App Store Review Guidelines (see "Interface and Apple platform guidelines" in `AGENTS.md`). That means:

- Start by reviewing every existing screen against the current guidelines (screenshots or a Simulator session on a Mac) and listing the gaps. Fold those gaps into the overhaul instead of fixing them one at a time beforehand.
- Design the new screens from current guidelines, not from the existing screens.
- Test with the largest text size, Dark Mode and VoiceOver as part of the QA pass for the overhaul.
- The overhaul is also the natural point to prepare the public App Store release, which is reviewed against the same guidelines.


## 2026-12-23 — conditional guarantees and additional invoice fees

Confirmed: actual case time triggers the conditional guarantee strictly above the threshold (e.g. >8 hours and <10 hours rounds to 10), automatically per employer with a per-shift override. The existing minimum remains separate. Both rules are frozen on the shift. At $400/h: 3h45m with a 5-hour floor earns $2,000; 8h earns $3,200; 8h1m earns $4,000; 10h1m earns $4,006.67. All cases remain visible; the actual case charge and the difference to guaranteed base pay are separate invoice rows. Existing invoice JSON and existing shift pay remain unchanged.

Additional fees are named positive dollar amounts, associated with one included shift or the entire invoice. They are stored only in the frozen invoice, as charges distinct from shift earnings. A dated fee is reported on that shift's date and site; an entire-invoice fee is reported at the end of the service period and excluded by a site-specific filter. They count in Report → Earnings and its PDF, not in scheduled bonus payouts or the estimated paycheck (no fee payout schedule was specified). Invoices can be created with fees alone. Deleting an invoice removes its invoice-entered fees from reports, but never changes shifts. Reenter those fees when recreating the invoice. Do not add a fee again if it was already recorded as a shift bonus. Never enter patient information.

Verification: Foundation-only Swift pay math covers boundary cases, cent rounding, fee totals, legacy snapshot compatibility, date/site attribution and fingerprint safety. Static verifier: `scripts/verify_conditional_guarantees_and_fees.py`. QA section C15 covers actual UI/PDF review before release.
