import SwiftUI
import SwiftData

// MARK: - Calendar View Mode

enum CalendarViewMode: String, CaseIterable {
    case month = "Month"
    case week = "Week"
}

// MARK: - Calendar View

struct CalendarView: View {
    @Query(sort: \Shift.date, order: .reverse) private var allShifts: [Shift]
    @State private var viewMode: CalendarViewMode = .month
    @State private var displayedDate: Date = Date()
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var activeSheet: CalendarSheet?

    private let calendar = Calendar.current

    private var displayedTitle: String {
        switch viewMode {
        case .month:
            return displayedDate.formatted(.dateTime.month(.wide).year())
        case .week:
            let start = weekStart
            let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
            return HomeFormat.range(start, end)
        }
    }

    private var weekStart: Date {
        let weekday = calendar.component(.weekday, from: displayedDate)
        let offset = weekday - calendar.firstWeekday
        let adjustedOffset = offset >= 0 ? offset : offset + 7
        return calendar.date(byAdding: .day, value: -adjustedOffset, to: calendar.startOfDay(for: displayedDate)) ?? displayedDate
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("View", selection: $viewMode) {
                        ForEach(CalendarViewMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 4) {
                        CalendarNavigationHeader(title: displayedTitle,
                                                 onPrevious: { move(-1) },
                                                 onNext: { move(1) })
                        if typeSize.isAccessibilitySize {
                            accessibleDays
                        } else {
                            WeekdayHeader()
                            if viewMode == .month {
                                monthGrid
                            } else {
                                weekContent
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))

                    if !visibleShifts.isEmpty {
                        CalendarSummaryCard(title: displayedTitle, shifts: visibleShifts)
                        if !typeSize.isAccessibilitySize {
                            ForEach(occupiedDays, id: \.self) { date in
                                WeekDayRow(date: date, shifts: shiftsOn(date: date)) {
                                    handleDayTap(date)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 680)
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Schedule")
            .settingsButton()
            .addShiftToolbarButton()
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Today") {
                        withAnimation { displayedDate = Date() }
                    }
                    .font(.body)
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .addShift(let date):
                    AddShiftView(initialDate: date)
                case .daySheet(let date):
                    CalendarDaySheet(
                        date: date,
                        shifts: shiftsOn(date: date)
                    )
                }
            }
        }
    }

    private var occupiedDays: [Date] {
        Set(visibleShifts.map { calendar.startOfDay(for: $0.date) }).sorted()
    }

    private func move(_ direction: Int) {
        let unit: Calendar.Component = viewMode == .month ? .month : .weekOfYear
        displayedDate = calendar.date(byAdding: unit, value: direction, to: displayedDate) ?? displayedDate
    }

    private var accessibleDays: some View {
        LazyVStack(alignment: .leading) {
            ForEach(viewMode == .month ? calendarDays.compactMap { $0 } : weekDays, id: \.self) { date in
                Button { handleDayTap(date) } label: {
                    VStack(alignment: .leading) {
                        Text(date.formatted(date: .complete, time: .omitted))
                        ForEach(shiftsOn(date: date)) { shift in
                            Text(shift.site?.name ?? "Shift").foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                Divider()
            }
        }
        .padding(.horizontal)
    }

    // MARK: - Month Grid

    private var monthGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
            ForEach(Array(calendarDays.enumerated()), id: \.offset) { _, date in
                if let date = date {
                    CalendarDayCell(
                        date: date,
                        shifts: shiftsOn(date: date),
                        isToday: calendar.isDateInToday(date)
                    ) {
                        handleDayTap(date)
                    }
                } else {
                    Color.clear
                        .frame(height: 52)
                }
            }
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Week Content

    private var weekContent: some View {
        VStack(spacing: 0) {
            // Week day headers as a row of day cells
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(weekDays, id: \.self) { date in
                    CalendarDayCell(
                        date: date,
                        shifts: shiftsOn(date: date),
                        isToday: calendar.isDateInToday(date)
                    ) {
                        handleDayTap(date)
                    }
                }
            }
            .padding(8)

        }
    }

    // MARK: - Calendar Grid Computation

    private var calendarDays: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: displayedDate) else { return [] }

        let firstDay = monthInterval.start
        let firstWeekday = calendar.component(.weekday, from: firstDay)
        let offset = (firstWeekday - calendar.firstWeekday + 7) % 7

        var days: [Date?] = Array(repeating: nil, count: offset)

        var current = firstDay
        while current < monthInterval.end {
            days.append(current)
            current = calendar.date(byAdding: .day, value: 1, to: current) ?? current
        }

        while days.count % 7 != 0 {
            days.append(nil)
        }

        return days
    }

    private var weekDays: [Date] {
        let start = weekStart
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private func shiftsOn(date: Date) -> [Shift] {
        allShifts.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    private var visibleShifts: [Shift] {
        switch viewMode {
        case .month:
            guard let interval = calendar.dateInterval(of: .month, for: displayedDate) else { return [] }
            return allShifts.filter { $0.date >= interval.start && $0.date < interval.end }
        case .week:
            let start = weekStart
            guard let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
            return allShifts.filter { $0.date >= start && $0.date < end }
        }
    }

    private func handleDayTap(_ date: Date) {
        activeSheet = shiftsOn(date: date).isEmpty ? .addShift(date) : .daySheet(date)
    }
}

private enum CalendarSheet: Identifiable {
    case addShift(Date)
    case daySheet(Date)

    var id: String {
        switch self {
        case .addShift(let date): return "add-\(date.timeIntervalSinceReferenceDate)"
        case .daySheet(let date): return "day-\(date.timeIntervalSinceReferenceDate)"
        }
    }
}

// MARK: - Calendar Navigation Header

struct CalendarNavigationHeader: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let onPrevious: () -> Void
    let onNext: () -> Void

    var body: some View {
        VStack {
            if typeSize.isAccessibilitySize {
                Text(title).font(.headline).multilineTextAlignment(.center)
            }
            controls
        }
    }

    private var controls: some View {
        HStack {
            Button(action: onPrevious) {
                Image(systemName: "chevron.backward")
                    .accessibilityLabel("Previous period")
                    .font(.title3.bold())
                    .frame(width: 44, height: 44)
            }

            Spacer()

            if !typeSize.isAccessibilitySize {
                Text(title).font(.title2.bold())
            }

            Spacer()

            Button(action: onNext) {
                Image(systemName: "chevron.forward")
                    .accessibilityLabel("Next period")
                    .font(.title3.bold())
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}

// MARK: - Weekday Header

struct WeekdayHeader: View {
    var body: some View {
        let calendar = Calendar.current
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7])
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .accessibilityHidden(true)
    }
}

struct CalendarDayCell: View {
    let date: Date
    let shifts: [Shift]
    let isToday: Bool
    let onTapDay: () -> Void

    var body: some View {
        Button(action: onTapDay) {
            VStack(spacing: 3) {
                Text(date.formatted(.dateTime.day()))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .font(.body.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? Color.white : Color.primary)
                    .frame(minWidth: 34, minHeight: 34)
                    .background(isToday ? Color.indigo : Color.clear, in: Circle())
                HStack(spacing: 3) {
                    ForEach(shifts.prefix(3)) { shift in
                        if shift.isOnCall {
                            Image(systemName: "phone.fill").font(.caption2).foregroundStyle(.orange)
                        } else {
                            Circle().fill(Color.accent).frame(width: 6, height: 6)
                        }
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
        .accessibilityValue(shifts.map { ($0.site?.name ?? "Shift") + ($0.isOnCall ? ", on call" : "") }.joined(separator: ", "))
        .accessibilityHint(shifts.isEmpty ? "Add a shift" : "Review shifts")
    }
}

// MARK: - Week Day Row// MARK: - Week Day Row

struct WeekDayRow: View {
    let date: Date
    let shifts: [Shift]
    let onTap: () -> Void

    private var dayLabel: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE, MMM d"
        return fmt.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(dayLabel)
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)

            ForEach(shifts) { shift in
                Button(action: onTap) {
                    CalendarDayShiftRow(shift: shift)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
        Divider()
    }
}

// MARK: - Day Sheet

struct CalendarDaySheet: View {
    let date: Date
    let shifts: [Shift]

    @Environment(\.dismiss) private var dismiss
    @State private var selectedShift: Shift?
    @State private var showAddShift = false

    private var sortedShifts: [Shift] {
        shifts.sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(sortedShifts) { shift in
                        Button {
                            selectedShift = shift
                        } label: {
                            CalendarDayShiftRow(shift: shift)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("\(sortedShifts.count) shift\(sortedShifts.count == 1 ? "" : "s")")
                }
            }
            .navigationTitle(date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        showAddShift = true
                    } label: {
                        Label("Add Shift", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $selectedShift) { shift in
                ShiftDetailView(shift: shift)
            }
            .sheet(isPresented: $showAddShift) {
                AddShiftView(initialDate: date)
            }
        }
    }
}

struct CalendarDayShiftRow: View {
    let shift: Shift

    private var streakBadgeText: String? {
        guard shift.hasStreakBonus else { return nil }
        return "Streak"
    }

    private var onCallBadgeText: String? {
        guard shift.isOnCall else { return nil }
        return shift.hasOnCallBonus ? "On-Call \(shift.onCallPay.formatted(.currency(code: "USD")))" : "On-Call"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shift.site?.name ?? "Unknown Site")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(shift.totalPay.formatted(.currency(code: "USD")))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accent)

                HStack(spacing: 6) {
                    if let onCallBadgeText {
                        Text(onCallBadgeText)
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.blue.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.blue)
                    }

                    if let streakBadgeText {
                        Text(streakBadgeText)
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.orange)
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Calendar Summary Card

struct CalendarSummaryCard: View {
    let title: String
    let shifts: [Shift]

    var totalPay: Decimal { shifts.reduce(0) { $0 + $1.totalPay } }
    var totalBase: Decimal { shifts.reduce(0) { $0 + $1.basePay } }
    var totalBonuses: Decimal { totalPay - totalBase }
    var onCallCount: Int { shifts.filter { $0.isOnCall }.count }
    var streakCount: Int { shifts.filter { $0.hasStreakBonus }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(HomeFormat.dollars(totalPay))
                .font(.title.bold().monospacedDigit())
            Text("\(shifts.count) \(shifts.count == 1 ? "shift" : "shifts")")
                .foregroundStyle(.secondary)
            if totalBonuses > 0 {
                Divider()
                LabeledContent("Base", value: HomeFormat.dollars(totalBase))
                LabeledContent("Bonuses", value: HomeFormat.dollars(totalBonuses))
            }
            if onCallCount > 0 {
                Label("\(onCallCount) on call", systemImage: "phone.badge.clock")
            }
            if streakCount > 0 {
                Label("\(streakCount) with streak bonus", systemImage: "target")
            }
        }
        .font(.subheadline)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}
