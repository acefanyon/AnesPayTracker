import SwiftUI
import SwiftData
import Charts

// MARK: - Home View

/// The first tab. Answers, without navigating: what has been earned in the
/// current work period, when is the next paycheck and how much is on it, and
/// how close the next streak bonus is.
///
/// All money figures come from existing engine/model logic (`Shift.totalPay`,
/// `StreakEngine.paycheckAggregationRows`, `StreakEngine.paycheckDate`) so Home
/// always agrees with the Pay Periods tab and the Paycheck Estimator report.
struct HomeView: View {
    @Query(sort: \Employer.name) private var employers: [Employer]
    @Query(sort: \Shift.date, order: .reverse) private var allShifts: [Shift]

    @State private var selectedShift: Shift?
    @State private var employerToSetUp: Employer?

    private var today: [Shift] {
        allShifts.filter { Calendar.current.isDateInToday($0.date) }
    }

    private var trackerShift: Shift? {
        if let running = CaseTracker.runningShift(in: caseTimeSites) { return running }
        guard caseTimeSites.count == 1, let site = caseTimeSites.first else { return nil }
        return CaseTracker.todaysShift(at: site)
    }

    private var upcoming: [Shift] {
        let end = Calendar.current.endOfDay(for: Date())
        return Array(allShifts.reversed().lazy.filter { $0.date > end }.prefix(3))
    }

    private var employersWithStreaks: [Employer] {
        employers.filter { $0.activeStreakRule != nil }
    }

    private var caseTimeSites: [Site] {
        employers.flatMap(\.caseTimeSites)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    WeeklyEarnings(shifts: allShifts)

                    // The summary below only reads data; this card is the
                    // one control on Home that records anything.
                    if !caseTimeSites.isEmpty {
                        CaseTrackerCard(sites: caseTimeSites, onOpenShift: { selectedShift = $0 })
                    }

                    let trackedID = trackerShift?.id
                    let entries = today.filter { $0.id != trackedID }
                    if !entries.isEmpty {
                        ShiftListCard(title: "Today’s shifts", shifts: entries) { selectedShift = $0 }
                    }

                    // Invoices due or unpaid; empty when there's nothing to do.
                    InvoiceHomeCards()

                    let next = upcoming
                    if !next.isEmpty {
                        ShiftListCard(title: "Up next", shifts: next) { selectedShift = $0 }
                    }

                    ForEach(employers) { employer in
                        EmployerPayOverview(
                            employer: employer,
                            showEmployerName: employers.count > 1,
                            onSetUpPaySchedule: { employerToSetUp = employer }
                        )
                    }

                    if !employersWithStreaks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Streaks")
                                    .font(.headline)
                                Spacer()
                                NavigationLink {
                                    StreakStatusContent()
                                } label: {
                                    Text("Details")
                                        .font(.subheadline.bold())
                                }
                            }
                            ForEach(employersWithStreaks) { employer in
                                if let rule = employer.activeStreakRule {
                                    HomeStreakCard(
                                        rule: rule,
                                        employerName: employers.count > 1 ? employer.name : nil
                                    )
                                }
                            }
                        }
                    }

                }
                .frame(maxWidth: 680)
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Today")
            .settingsButton()
            .addShiftToolbarButton()
            .sheet(item: $selectedShift) { shift in
                ShiftDetailView(shift: shift)
            }
            .sheet(item: $employerToSetUp) { employer in
                EmployerSetupWizard(mode: .edit, sourceEmployer: employer)
            }
        }
    }
}

/// Shift pay only. Invoice fees belong to the service-date report.
private struct WeeklyEarnings: View {
    let shifts: [Shift]
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Day: Identifiable {
        let id: Date
        let amount: Decimal
    }

    private var week: [Day] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dates = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        guard let first = dates.first else { return [] }
        var totals: [Date: Decimal] = [:]
        for shift in shifts {
            if shift.date < first { break } // Query is newest first.
            totals[calendar.startOfDay(for: shift.date), default: 0] += shift.totalPay
        }
        return dates.map { Day(id: $0, amount: totals[$0] ?? 0) }
    }

    var body: some View {
        let days = week
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 10) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.subheadline.weight(.medium))
            Text(HomeFormat.dollars(days.last?.amount ?? 0))
                .font(.largeTitle.bold().monospacedDigit())
                .contentTransition(.numericText())
                .privacySensitive()
            Text("Today’s shift pay").font(.subheadline)
            Divider().overlay(.white.opacity(0.3)).padding(.vertical, 4)
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last 7 days").font(.footnote)
                    Text(HomeFormat.dollars(days.reduce(0) { $0 + $1.amount }))
                        .font(.headline.monospacedDigit()).privacySensitive()
                }
                if typeSize.isAccessibilitySize {
                    DisclosureGroup("Daily pay") {
                        ForEach(days) { day in
                            LabeledContent(HomeFormat.weekdayDate(day.id), value: HomeFormat.dollars(day.amount))
                        }
                    }
                    .tint(.white)
                    .privacySensitive()
                } else {
                    Spacer()
                    VStack(spacing: 4) {
                        Chart(days) { day in
                            BarMark(x: .value("Day", day.id, unit: .day),
                                    y: .value("Shift pay", NSDecimalNumber(decimal: day.amount).doubleValue))
                                .foregroundStyle(day.id == days.last?.id ? Color.white : Color.mint)
                                .cornerRadius(4)
                                .accessibilityLabel(HomeFormat.weekdayDate(day.id))
                                .accessibilityValue(HomeFormat.dollars(day.amount))
                        }
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .frame(height: 46)
                        HStack(spacing: 0) {
                            ForEach(days) { day in
                                Text(day.id.formatted(.dateTime.weekday(.narrow)))
                                    .font(.caption2)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    .frame(maxWidth: 152)
                    .privacySensitive()
                }
            }
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.045, green: 0.13, blue: 0.24),
                                             Color(red: 0.02, green: 0.36, blue: 0.39)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

// MARK: - Employer Pay Overview

/// Two cards per employer, kept deliberately separate because pay lags work:
/// the current *work* period (earning now, paid later) and the next *paycheck*
/// (usually for an earlier work period, plus any bonuses scheduled onto it).
struct EmployerPayOverview: View {
    let employer: Employer
    let showEmployerName: Bool
    let onSetUpPaySchedule: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showEmployerName {
                Text(employer.name)
                    .font(.headline)
            }
            // Without a known period end date the engine's period dates are
            // guesses, so don't present them as fact.
            if employer.hasReliablePayPeriods {
                CurrentWorkPeriodCard(employer: employer, showsPaycheckDate: employer.hasPaycheckSchedule)
            }
            if employer.hasPaycheckSchedule {
                NextPaycheckCard(employer: employer)
            } else {
                PayScheduleReminderRow(
                    title: employer.hasReliablePayPeriods ? "Set up paydays" : "Set up pay schedule",
                    action: onSetUpPaySchedule
                )
            }
        }
    }
}

// MARK: - Current Work Period

struct CurrentWorkPeriodCard: View {
    let employer: Employer
    let showsPaycheckDate: Bool

    private let calendar = Calendar.current

    private var bounds: (start: Date, end: Date) {
        StreakEngine.payPeriodBounds(containing: Date(), employer: employer)
    }

    private var periodShifts: [Shift] {
        let (start, end) = bounds
        let endOfPeriod = calendar.endOfDay(for: end)
        return employer.sites
            .flatMap(\.shifts)
            .filter { $0.date >= start && $0.date <= endOfPeriod }
    }

    private var workedShifts: [Shift] {
        let endOfToday = calendar.endOfDay(for: Date())
        return periodShifts.filter { $0.date <= endOfToday }
    }

    private var scheduledShifts: [Shift] {
        let endOfToday = calendar.endOfDay(for: Date())
        return periodShifts.filter { $0.date > endOfToday }
    }

    private var earnedSoFar: Decimal { workedShifts.reduce(0) { $0 + $1.totalPay } }
    private var scheduledPay: Decimal { scheduledShifts.reduce(0) { $0 + $1.totalPay } }

    private var dayProgress: (current: Int, total: Int) {
        let (start, end) = bounds
        let total = (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
        let current = (calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: Date())).day ?? 0) + 1
        return (min(max(current, 1), total), max(total, 1))
    }

    private var paycheckDate: Date {
        StreakEngine.paycheckDate(for: Date(), employer: employer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Work period · \(HomeFormat.range(bounds.start, bounds.end))")
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Text(HomeFormat.dollars(earnedSoFar))
                .font(.title.bold().monospacedDigit())
            Text(summaryText).font(.subheadline)
            ProgressView(value: Double(dayProgress.current), total: Double(dayProgress.total))
                .padding(.vertical, 4)
                .accessibilityHidden(true)
            Text("Day \(dayProgress.current) of \(dayProgress.total)")
            if showsPaycheckDate {
                Text("Payday · \(HomeFormat.weekdayDate(paycheckDate))")
            }
        }
        .font(.footnote)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private var summaryText: String {
        let count = workedShifts.count
        var text = count == 0
            ? "No shifts worked yet this period"
            : "Earned so far · \(count) shift\(count == 1 ? "" : "s")"
        if !scheduledShifts.isEmpty {
            text += " · \(HomeFormat.dollars(scheduledPay)) more scheduled"
        }
        return text
    }
}

// MARK: - Next Paycheck

struct NextPaycheckCard: View {
    let employer: Employer

    /// Rows from the same engine the Paycheck Estimator report uses, so the two
    /// always agree. Bonuses can land on a different paycheck than the base pay
    /// they were earned with (e.g. quarterly streak payouts).
    private var nextPaycheckRows: [PaycheckAggregationRow] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        let upcoming = employer.sites
            .flatMap(\.shifts)
            .flatMap { StreakEngine.paycheckAggregationRows(for: $0) }
            .filter { $0.paycheckDate >= startOfToday }
        guard let next = upcoming.map(\.paycheckDate).min() else { return [] }
        return upcoming.filter { Calendar.current.isDate($0.paycheckDate, inSameDayAs: next) }
    }

    var body: some View {
        let rows = nextPaycheckRows
        VStack(alignment: .leading, spacing: 8) {
            Text("Next paycheck")
                .font(.footnote.bold())
                .textCase(.uppercase)
                .foregroundStyle(.secondary)

            if let date = rows.first?.paycheckDate {
                HStack(alignment: .firstTextBaseline) {
                    Text(HomeFormat.weekdayDate(date))
                        .font(.title3.bold())
                    Spacer()
                    Text(HomeFormat.dollars(total(rows)))
                        .font(.title3.bold())
                        .foregroundStyle(Color.accent)
                }

                if let coverage = coverageText(rows) {
                    Text(coverage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                let bonusTotal = total(rows.filter { $0.componentName != "Base Pay" })
                if bonusTotal > 0 {
                    Text("Includes \(HomeFormat.dollars(bonusTotal)) in bonuses")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                Text("Estimate based on logged shifts")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                Text("No upcoming paychecks from logged shifts yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private func total(_ rows: [PaycheckAggregationRow]) -> Decimal {
        rows.reduce(0) { $0 + $1.amount }
    }

    private func coverageText(_ rows: [PaycheckAggregationRow]) -> String? {
        let baseRows = rows.filter { $0.componentName == "Base Pay" }
        guard let start = baseRows.map(\.aggregationStart).min(),
              let end = baseRows.map(\.aggregationEnd).max() else { return nil }
        return "For work \(HomeFormat.range(start, end))"
    }
}

// MARK: - Pay Schedule Reminder

/// One compact, tappable line instead of a paragraph of directions. Opens the
/// employer editor, where "Use paycheck calendar anchors" lives.
struct PayScheduleReminderRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text("Add a pay-period end date and its paycheck date")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the employer editor")
    }
}

// MARK: - Streak Card

struct HomeStreakCard: View {
    let rule: StreakRule
    let employerName: String?

    var body: some View {
        let progress = StreakEngine.progress(for: rule)
        VStack(alignment: .leading, spacing: 10) {
            if let employerName {
                Text(employerName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(progress.displayText)
                .font(.subheadline.bold())
                .foregroundStyle(progress.isComplete ? .green : .primary)
            StreakProgressBar(current: progress.completedDays, required: progress.requiredDays)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}

// MARK: - Recent Shifts

struct ShiftListCard: View {
    let title: String
    let shifts: [Shift]
    let onSelect: (Shift) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)

            VStack(spacing: 0) {
                ForEach(shifts) { shift in
                    Button {
                        onSelect(shift)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shift.site?.name ?? "—")
                                    .font(.body.bold())
                                    .foregroundStyle(.primary)
                                Text("\(HomeFormat.weekdayDate(shift.date)) · \(durationText(shift))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(HomeFormat.dollars(shift.totalPay))
                                .font(.body.bold())
                                .foregroundStyle(Color.accent)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if shift.id != shifts.last?.id {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private func durationText(_ shift: Shift) -> String {
        switch shift.payUnit {
        case .perDay:
            let fraction = shift.dayFraction ?? .full
            return fraction == .full ? "Full day" : "\(fraction.label) day"
        case .perHour:
            return shift.hoursLabel
        }
    }
}

// MARK: - Formatting

enum HomeFormat {
    static func dollars(_ amount: Decimal) -> String {
        amount.formatted(.currency(code: "USD"))
    }

    static func weekdayDate(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func range(_ start: Date, _ end: Date) -> String {
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "\(start.formatted(format)) – \(end.formatted(format))"
    }
}
