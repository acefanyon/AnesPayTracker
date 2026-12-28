import Foundation

// Foundation only: this file is also compiled on its own by
// scripts/swift_tests/pay_math, so it must not import SwiftUI or SwiftData.

enum PaycheckDateMath {

    /// Calendar-based periods ending on the 14th and the final day of each
    /// month. Bounds are inclusive calendar days at the start of each day.
    static func semiMonthlyPeriodBounds(containing date: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let day = calendar.startOfDay(for: date)
        guard let month = calendar.dateInterval(of: .month, for: day),
              let middle = calendar.date(byAdding: .day, value: 14, to: month.start),
              let firstEnd = calendar.date(byAdding: .day, value: -1, to: middle),
              let lastEnd = calendar.date(byAdding: .day, value: -1, to: month.end) else {
            return (day, day)
        }
        return day < middle ? (month.start, firstEnd) : (middle, lastEnd)
    }

    static func semiMonthlyPaycheckDate(for date: Date, calendar: Calendar) -> Date {
        let end = semiMonthlyPeriodBounds(containing: date, calendar: calendar).end
        return calendar.date(byAdding: .day, value: 1, to: end) ?? end
    }

    /// Monthly pay with a known pairing of period end and paycheck date keeps
    /// that pairing every month. Example: the period ending Oct 31 was paid
    /// Nov 15, so the period ending Nov 30 is paid Dec 15.
    static func monthlyPaycheckDate(
        periodEnd: Date,
        periodEndAnchor: Date,
        paycheckAnchor: Date,
        calendar: Calendar
    ) -> Date? {
        let anchor = calendar.dateComponents([.year, .month], from: periodEndAnchor)
        let period = calendar.dateComponents([.year, .month], from: periodEnd)
        guard let anchorYear = anchor.year, let anchorMonth = anchor.month,
              let periodYear = period.year, let periodMonth = period.month else { return nil }
        let months = (periodYear - anchorYear) * 12 + (periodMonth - anchorMonth)
        return calendar.date(byAdding: .month, value: months, to: calendar.startOfDay(for: paycheckAnchor))
    }
}
