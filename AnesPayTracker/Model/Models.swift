import Foundation
import SwiftData

// MARK: - Employer

@Model
final class Employer {
    var id: UUID
    var name: String
    var contactPersons: [ContactPerson]
    var payCadence: PayCadence
    var customCadenceDays: Int?
    var payPeriodEndAnchorDate: Date?
    var paycheckAnchorDate: Date?
    var paycheckDelayPeriods: Int = 1
    var defaultOnCallAmount: Decimal = 0
    /// Per-hour sites of this employer pay only for time inside cases, not
    /// for time between them. A site can opt out (`Site.optsOutOfCaseTime`).
    var paysCaseTimeOnly: Bool = false
    /// Hours paid on a light day at case-time sites. nil = no minimum.
    var dailyMinimumHours: Double?
    /// Optional second guarantee, triggered strictly above worked hours.
    var caseRoundUpAfterHours: Int?
    var caseRoundUpToHours: Int?
    /// Two-character code used in invoice numbers (EN in EN-041326).
    var invoiceCode: String?
    /// Name and address printed under "Invoice for". nil = use `name`.
    var billingName: String?
    var billingAddress: String?
    /// How often to remind the user to invoice this employer. nil = never.
    var invoiceCadence: InvoiceCadence?
    /// A known last day of an invoice period, for weekly schedules.
    var invoicePeriodEndAnchor: Date?
    /// Invoice reminders cover shifts from the period containing this date on,
    /// so turning reminders on doesn't flag months of history.
    var invoiceRemindersStartDate: Date?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Site.employer)
    var sites: [Site]

    @Relationship(deleteRule: .cascade, inverse: \StreakRule.employer)
    var streakRules: [StreakRule]

    @Relationship(deleteRule: .cascade, inverse: \CustomBonusType.employer)
    var customBonusTypes: [CustomBonusType]

    init(
        id: UUID = UUID(),
        name: String,
        contactPersons: [ContactPerson] = [],
        payCadence: PayCadence = .biweekly,
        customCadenceDays: Int? = nil,
        payPeriodEndAnchorDate: Date? = nil,
        paycheckAnchorDate: Date? = nil,
        paycheckDelayPeriods: Int = 1,
        defaultOnCallAmount: Decimal = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.contactPersons = contactPersons
        self.payCadence = payCadence
        self.customCadenceDays = customCadenceDays
        self.payPeriodEndAnchorDate = payPeriodEndAnchorDate
        self.paycheckAnchorDate = paycheckAnchorDate
        self.paycheckDelayPeriods = paycheckDelayPeriods
        self.defaultOnCallAmount = defaultOnCallAmount
        self.createdAt = createdAt
        self.sites = []
        self.streakRules = []
        self.customBonusTypes = []
    }

    var activeStreakRules: [StreakRule] {
        streakRules
            .filter { $0.isActive }
            .sorted {
                if $0.createdAt == $1.createdAt {
                    return $0.id.uuidString > $1.id.uuidString
                }
                return $0.createdAt > $1.createdAt
            }
    }

    var activeStreakRule: StreakRule? {
        activeStreakRules.first
    }

    /// Whether `StreakEngine.payPeriodBounds` reflects this employer's real
    /// schedule. Monthly and semi-monthly periods follow the calendar. Weekly, biweekly and
    /// custom cadences need a known pay-period end date; without one the
    /// engine falls back to guessed (Monday- or Jan-1-based) periods.
    var hasReliablePayPeriods: Bool {
        payCadence == .monthly || payCadence == .semiMonthly || payPeriodEndAnchorDate != nil
    }

    /// Sites where shifts are entered as a list of cases.
    var caseTimeSites: [Site] {
        sites.filter(\.tracksCaseTime).sorted { $0.name < $1.name }
    }

    /// Paydays are known from the calendar or a configured pair of anchors.
    var hasPaycheckSchedule: Bool {
        payCadence == .semiMonthly || (payPeriodEndAnchorDate != nil && paycheckAnchorDate != nil)
    }

    func activateOnlyStreakRule(_ selectedRule: StreakRule) {
        for rule in streakRules {
            rule.isActive = (rule.id == selectedRule.id)
        }
    }

    func keepOnlyNewestActiveStreakRule() {
        guard let activeRule = activeStreakRule else { return }
        activateOnlyStreakRule(activeRule)
    }
}

// MARK: - Custom Bonus Type

@Model
final class CustomBonusType {
    var id: UUID
    var employer: Employer?
    var name: String
    var payUnit: PayUnit
    var defaultAmount: Decimal = 0
    var payoutSchedule: BonusPayoutSchedule = BonusPayoutSchedule.serviceDate
    var proratesPartialDay: Bool = true
    var createdAt: Date

    init(
        id: UUID = UUID(),
        employer: Employer? = nil,
        name: String,
        payUnit: PayUnit = .perDay,
        defaultAmount: Decimal = 0,
        payoutSchedule: BonusPayoutSchedule = .serviceDate,
        proratesPartialDay: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.employer = employer
        self.name = name
        self.payUnit = payUnit
        self.defaultAmount = defaultAmount
        self.payoutSchedule = payoutSchedule
        self.proratesPartialDay = proratesPartialDay
        self.createdAt = createdAt
    }
}

// MARK: - Contact Person

@Model
final class ContactPerson {
    var id: UUID
    var name: String
    var role: String?
    var phone: String?
    var email: String?

    init(id: UUID = UUID(), name: String, role: String? = nil, phone: String? = nil, email: String? = nil) {
        self.id = id
        self.name = name
        self.role = role
        self.phone = phone
        self.email = email
    }
}

// MARK: - Site

@Model
final class Site {
    var id: UUID
    var name: String
    var employer: Employer?
    var payUnit: PayUnit
    var baseAmount: Decimal
    /// Turns case-time pay off for this site when its employer has it on.
    var optsOutOfCaseTime: Bool = false
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Shift.site)
    var shifts: [Shift]

    init(
        id: UUID = UUID(),
        name: String,
        employer: Employer? = nil,
        payUnit: PayUnit = .perDay,
        baseAmount: Decimal = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.employer = employer
        self.payUnit = payUnit
        self.baseAmount = baseAmount
        self.createdAt = createdAt
        self.shifts = []
    }

    /// New shifts at this site are entered as cases and paid for case time only.
    var tracksCaseTime: Bool {
        payUnit == .perHour && (employer?.paysCaseTimeOnly ?? false) && !optsOutOfCaseTime
    }

    var initials: String {
        let words = name.split(separator: " ")
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}

// MARK: - Watch delivery receipt (lab only)

/// Saved in the same transaction as the case. A replay never creates a second
/// case, even if the original case has since been edited or deleted.
@Model
final class WatchCaseReceipt {
    var commandID: UUID = UUID()
    var commandData: Data = Data()
    var resultRaw: String = "saved"
    var errorMessage: String?

    init(commandID: UUID, commandData: Data) {
        self.commandID = commandID
        self.commandData = commandData
    }
}

// MARK: - Shift

@Model
final class Shift {
    var id: UUID
    var site: Site?
    var date: Date
    var payUnit: PayUnit
    var dayFraction: DayFraction?
    var hoursWorked: Double?
    var clockInAt: Date?
    var clockOutAt: Date?
    /// Non-nil marks a case-time shift: pay comes from these cases, not from
    /// `hoursWorked` (which then mirrors the worked case hours for display).
    var cases: [ShiftCase]?
    /// The employer's daily minimum when this shift was saved, so a later
    /// change to the employer never rewrites this shift's pay.
    var guaranteedMinimumHours: Double?
    /// Frozen conditional guarantee; nil for pre-existing or opted-out shifts.
    var caseRoundUpAfterHours: Int?
    var caseRoundUpToHours: Int?
    var baseAmount: Decimal
    var isOnCall: Bool = false
    var onCallAmount: Decimal?
    var splashAmount: Decimal?
    var bonusSplashAmount: Decimal?
    var streakBonusAmount: Decimal?
    var streakRuleTriggeredID: UUID?
    var streakQualifiedShiftCount: Int?
    var streakPerDayBonusAmount: Decimal?
    var streakPayoutSchedule: BonusPayoutSchedule?
    var streakQualifiedForPayout: Bool = false
    var customBonuses: [AppliedCustomBonus]?
    var notes: String?
    var sourceNote: SourceNote?
    var editHistory: [EditRecord]
    var calendarEventID: String?
    var createdAt: Date
    var lastEditedAt: Date?

    init(
        id: UUID = UUID(),
        site: Site? = nil,
        date: Date = Date(),
        payUnit: PayUnit = .perDay,
        dayFraction: DayFraction? = .full,
        hoursWorked: Double? = nil,
        clockInAt: Date? = nil,
        clockOutAt: Date? = nil,
        cases: [ShiftCase]? = nil,
        guaranteedMinimumHours: Double? = nil,
        caseRoundUpAfterHours: Int? = nil,
        caseRoundUpToHours: Int? = nil,
        baseAmount: Decimal = 0,
        isOnCall: Bool = false,
        onCallAmount: Decimal? = nil,
        splashAmount: Decimal? = nil,
        bonusSplashAmount: Decimal? = nil,
        streakBonusAmount: Decimal? = nil,
        streakRuleTriggeredID: UUID? = nil,
        streakQualifiedShiftCount: Int? = nil,
        streakPerDayBonusAmount: Decimal? = nil,
        streakPayoutSchedule: BonusPayoutSchedule? = nil,
        streakQualifiedForPayout: Bool = false,
        customBonuses: [AppliedCustomBonus]? = nil,
        notes: String? = nil,
        sourceNote: SourceNote? = nil,
        editHistory: [EditRecord] = [],
        calendarEventID: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.site = site
        self.date = date
        self.payUnit = payUnit
        self.dayFraction = dayFraction
        self.hoursWorked = hoursWorked
        self.clockInAt = clockInAt
        self.clockOutAt = clockOutAt
        self.cases = cases
        self.guaranteedMinimumHours = guaranteedMinimumHours
        self.caseRoundUpAfterHours = caseRoundUpAfterHours
        self.caseRoundUpToHours = caseRoundUpToHours
        self.baseAmount = baseAmount
        self.isOnCall = isOnCall
        self.onCallAmount = onCallAmount
        self.splashAmount = splashAmount
        self.bonusSplashAmount = bonusSplashAmount
        self.streakBonusAmount = streakBonusAmount
        self.streakRuleTriggeredID = streakRuleTriggeredID
        self.streakQualifiedShiftCount = streakQualifiedShiftCount
        self.streakPerDayBonusAmount = streakPerDayBonusAmount
        self.streakPayoutSchedule = streakPayoutSchedule
        self.streakQualifiedForPayout = streakQualifiedForPayout
        self.customBonuses = customBonuses
        self.notes = notes
        self.sourceNote = sourceNote
        self.editHistory = editHistory
        self.calendarEventID = calendarEventID
        self.createdAt = createdAt
        self.lastEditedAt = nil
    }

    var basePay: Decimal {
        switch payUnit {
        case .perDay:
            return baseAmount * (dayFraction?.multiplier ?? 1)
        case .perHour:
            if isCaseTracked {
                return CaseTimeCalculator.pay(rate: baseAmount, paidMinutes: paidCaseMinutes)
            }
            return baseAmount * Decimal(hoursWorked ?? 0)
        }
    }

    // MARK: Case time

    var isCaseTracked: Bool { payUnit == .perHour && cases != nil }

    var sortedCases: [ShiftCase] { CaseTimeCalculator.sorted(cases ?? []) }

    var runningCase: ShiftCase? { (cases ?? []).first(where: \.isRunning) }

    /// Minutes actually worked inside cases.
    var caseMinutes: Int { CaseTimeCalculator.totalMinutes(cases ?? []) }

    /// Minutes paid: case minutes, raised to the daily minimum on a light day.
    var paidCaseMinutes: Int {
        CaseTimeCalculator.paidMinutes(caseMinutes: caseMinutes, minimumHours: guaranteedMinimumHours, roundUpAfterHours: caseRoundUpAfterHours, roundUpToHours: caseRoundUpToHours)
    }

    var guaranteeLabel: String {
        CaseTimeCalculator.guaranteeLabel(caseMinutes: caseMinutes, paidMinutes: paidCaseMinutes, minimumHours: guaranteedMinimumHours, roundUpAfterHours: caseRoundUpAfterHours, roundUpToHours: caseRoundUpToHours)
    }

    /// Extra minutes paid because of a guarantee (0 on a normal day).
    var minimumAdjustmentMinutes: Int { paidCaseMinutes - caseMinutes }

    /// Paid time for an hourly shift: "7 h 31 m" for case shifts, "8 hrs" otherwise.
    var hoursLabel: String {
        isCaseTracked
            ? CaseTimeCalculator.durationLabel(minutes: paidCaseMinutes)
            : "\((hoursWorked ?? 0).formatted()) hrs"
    }

    var compactHoursLabel: String {
        isCaseTracked
            ? CaseTimeCalculator.durationLabel(minutes: paidCaseMinutes, compact: true)
            : "\((hoursWorked ?? 0).formatted())h"
    }

    var bonusPay: Decimal {
        onCallPay
        +
        (splashAmount ?? 0)
        + (bonusSplashAmount ?? 0)
        + (customBonuses ?? []).reduce(Decimal(0)) { $0 + $1.totalAmount }
    }

    var onCallPay: Decimal {
        isOnCall ? (onCallAmount ?? 0) : 0
    }

    var totalPay: Decimal {
        basePay
        + bonusPay
        + (streakBonusAmount ?? 0)
    }

    var isEdited: Bool { lastEditedAt != nil }
    var hasOnCallBonus: Bool { isOnCall && (onCallAmount ?? 0) > 0 }
    var hasStreakBonus: Bool { (streakBonusAmount ?? 0) > 0 }
    var hasDeferredStreakPayout: Bool { streakQualifiedForPayout && (streakPerDayBonusAmount ?? 0) > 0 }
}

// MARK: - Invoice

/// A created invoice. Its printed content is frozen in `snapshotData` (an
/// encoded `InvoiceSnapshot`), so it stays as issued even if the shifts, the
/// employer or the sender's details change or are deleted later.
@Model
final class Invoice {
    var id: UUID
    var number: String
    var employerID: UUID?
    var billToName: String
    var periodStart: Date
    var periodEnd: Date
    var issuedOn: Date
    var dueOn: Date?
    var totalCents: Int
    var notes: String?
    var snapshotData: Data
    /// When payment arrived, if the user tracks payments. nil = not paid.
    var paidOn: Date?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        number: String,
        employerID: UUID?,
        billToName: String,
        periodStart: Date,
        periodEnd: Date,
        issuedOn: Date,
        dueOn: Date?,
        totalCents: Int,
        notes: String?,
        snapshotData: Data,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.number = number
        self.employerID = employerID
        self.billToName = billToName
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.issuedOn = issuedOn
        self.dueOn = dueOn
        self.totalCents = totalCents
        self.notes = notes
        self.snapshotData = snapshotData
        self.createdAt = createdAt
    }

    var snapshot: InvoiceSnapshot? {
        try? JSONDecoder().decode(InvoiceSnapshot.self, from: snapshotData)
    }

    var total: Decimal { InvoiceMath.dollars(cents: totalCents) }

    var shiftIDs: Set<UUID> { Set(snapshot?.days.map(\.id) ?? []) }
}

// MARK: - Streak Rule

@Model
final class StreakRule {
    var id: UUID
    var employer: Employer?
    var requiredDays: Int
    var windowType: StreakWindowType
    var windowDays: Int?
    var bonusAmount: Decimal
    var postThresholdPerDayAmount: Decimal?
    var payoutSchedule: BonusPayoutSchedule = BonusPayoutSchedule.nextQuarterlyPayout
    var countsPartialDaysAsFullShift: Bool = true
    var awardsOnShiftsAfterThreshold: Bool = true
    var isActive: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        employer: Employer? = nil,
        requiredDays: Int = 4,
        windowType: StreakWindowType = .rollingDays,
        windowDays: Int? = 14,
        bonusAmount: Decimal = 0,
        postThresholdPerDayAmount: Decimal? = nil,
        payoutSchedule: BonusPayoutSchedule = .nextQuarterlyPayout,
        countsPartialDaysAsFullShift: Bool = true,
        awardsOnShiftsAfterThreshold: Bool = true,
        isActive: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.employer = employer
        self.requiredDays = requiredDays
        self.windowType = windowType
        self.windowDays = windowDays
        self.bonusAmount = bonusAmount
        self.postThresholdPerDayAmount = postThresholdPerDayAmount
        self.payoutSchedule = payoutSchedule
        self.countsPartialDaysAsFullShift = countsPartialDaysAsFullShift
        self.awardsOnShiftsAfterThreshold = awardsOnShiftsAfterThreshold
        self.isActive = isActive
        self.createdAt = createdAt
    }

    var description: String {
        let rewardText: String
        if let postThresholdPerDayAmount {
            rewardText = "\(postThresholdPerDayAmount.formatted(.currency(code: "USD")))/day after threshold"
        } else {
            rewardText = bonusAmount.formatted(.currency(code: "USD"))
        }

        switch windowType {
        case .rollingDays:
            return "Work \(requiredDays) days in \(windowDays ?? 14) days → \(rewardText)"
        case .calendarMonth:
            return "Work \(requiredDays) days in calendar month → \(rewardText)"
        case .calendarQuarter:
            return "Work \(requiredDays) days in calendar quarter → \(rewardText)"
        case .payPeriod:
            return "Work \(requiredDays) days in pay period → \(rewardText)"
        }
    }
}

// MARK: - Value Types (Codable for SwiftData storage)

struct SourceNote: Codable {
    var contactName: String
    var contactedOn: Date
    var channel: ContactChannel

    enum ContactChannel: String, Codable, CaseIterable {
        case text = "Text"
        case email = "Email"
        case call = "Call"
        case inPerson = "In Person"
    }
}

struct EditRecord: Codable, Identifiable {
    var id: UUID = UUID()
    var editedAt: Date
    var summary: String
}

struct AppliedCustomBonus: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var payUnit: PayUnit
    var amount: Decimal
    var quantity: Double
    var payoutSchedule: BonusPayoutSchedule = .serviceDate
    var proratesPartialDay: Bool = false

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case payUnit
        case amount
        case quantity
        case payoutSchedule
        case proratesPartialDay
    }

    init(id: UUID = UUID(), name: String, payUnit: PayUnit, amount: Decimal, quantity: Double, payoutSchedule: BonusPayoutSchedule = .serviceDate, proratesPartialDay: Bool = false) {
        self.id = id
        self.name = name
        self.payUnit = payUnit
        self.amount = amount
        self.quantity = quantity
        self.payoutSchedule = payoutSchedule
        self.proratesPartialDay = proratesPartialDay
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        payUnit = try container.decode(PayUnit.self, forKey: .payUnit)
        amount = try container.decode(Decimal.self, forKey: .amount)
        quantity = try container.decode(Double.self, forKey: .quantity)
        payoutSchedule = try container.decodeIfPresent(BonusPayoutSchedule.self, forKey: .payoutSchedule) ?? .serviceDate
        proratesPartialDay = try container.decodeIfPresent(Bool.self, forKey: .proratesPartialDay) ?? false
    }

    var totalAmount: Decimal {
        switch payUnit {
        case .perDay:
            return amount * Decimal(quantity)
        case .perHour:
            return amount * Decimal(quantity)
        }
    }
}

struct PaycheckAggregationRow: Identifiable {
    var id: UUID = UUID()
    var shiftID: UUID
    var serviceDate: Date
    var aggregationStart: Date
    var aggregationEnd: Date
    var paycheckDate: Date
    var employerName: String
    var siteName: String
    var componentName: String
    var amount: Decimal
}

// MARK: - Enums

enum PayCadence: String, Codable, CaseIterable {
    case weekly = "Weekly"
    case biweekly = "Biweekly"
    case semiMonthly = "Semi-monthly"
    case monthly = "Monthly"
    case custom = "Custom"

    static let semiMonthlyDescription = "Work from the 1st–14th is paid on the 15th. Work from the 15th through the last day of the month is paid on the 1st of the next month."

    func periodLengthDays(customDays: Int?) -> Int? {
        switch self {
        case .weekly: return 7
        case .biweekly: return 14
        case .monthly, .semiMonthly: return nil
        case .custom: return max(1, customDays ?? 14)
        }
    }
}

enum PayUnit: String, Codable, CaseIterable {
    case perDay = "Per Day"
    case perHour = "Per Hour"
}

enum DayFraction: String, Codable, CaseIterable {
    case quarter = "¼"
    case half = "½"
    case threeQuarter = "¾"
    case full = "Full"

    var multiplier: Decimal {
        switch self {
        case .quarter: return Decimal(0.25)
        case .half: return Decimal(0.5)
        case .threeQuarter: return Decimal(0.75)
        case .full: return Decimal(1.0)
        }
    }

    var label: String { rawValue }

    var accessibilityLabel: String {
        switch self {
        case .quarter: return "Quarter Day"
        case .half: return "Half Day"
        case .threeQuarter: return "Three Quarter Day"
        case .full: return "Full Day"
        }
    }
}

enum StreakWindowType: String, Codable, CaseIterable {
    case rollingDays = "Rolling Days"
    case calendarMonth = "Calendar Month"
    case calendarQuarter = "Calendar Quarter"
    case payPeriod = "Pay Period"
}


enum BonusPayoutSchedule: String, Codable, CaseIterable {
    case serviceDate = "Service Date"
    case nextMonthlyPayout = "Next Monthly Payout"
    case nextQuarterlyPayout = "Next Quarterly Payout"

    var shortLabel: String {
        switch self {
        case .serviceDate: return "Paid with shift"
        case .nextMonthlyPayout: return "Monthly, next check"
        case .nextQuarterlyPayout: return "Quarterly, next check"
        }
    }

    var descriptiveLabel: String {
        switch self {
        case .serviceDate: return "Bonus appears on the same shift / paycheck as the shift date. No aggregation delay."
        case .nextMonthlyPayout: return "All bonuses earned within a calendar month are summed and paid on the last check of the following month."
        case .nextQuarterlyPayout: return "All bonuses earned within a quarter (Jan\u{2013}Mar, Apr\u{2013}Jun, etc.) are summed and paid on the last check of the month following that quarter."
        }
    }

    var displayName: String {
        switch self {
        case .serviceDate: return "Paid with Shift"
        case .nextMonthlyPayout: return "Aggregated Monthly, Paid Next Month"
        case .nextQuarterlyPayout: return "Aggregated Quarterly, Paid Next Quarter"
        }
    }

    func payoutDate(for serviceDate: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .serviceDate:
            return serviceDate
        case .nextMonthlyPayout:
            // Last day of the month following the service date's month.
            var comps = calendar.dateComponents([.year, .month], from: serviceDate)
            comps.month = (comps.month ?? 1) + 1
            // Move to the first day of the following month, then subtract one day
            guard let firstOfNextMonth = calendar.date(from: comps) else { return serviceDate }
            guard let lastOfNextMonth = calendar.date(byAdding: .day, value: -1, to: calendar.date(byAdding: .month, value: 1, to: firstOfNextMonth) ?? firstOfNextMonth) else { return serviceDate }
            return lastOfNextMonth
        case .nextQuarterlyPayout:
            // Aggregated over the quarter, paid on the last check of the
            // month following the quarter's end.
            // Q1 (Jan–Mar) → April  (last day)
            // Q2 (Apr–Jun) → July   (last day)
            // Q3 (Jul–Sep) → October (last day)
            // Q4 (Oct–Dec) → January next year (last day)
            let comps = calendar.dateComponents([.year, .month], from: serviceDate)
            let month = comps.month ?? 1
            var payoutMonth = DateComponents()
            payoutMonth.year = comps.year
            switch month {
            case 1...3:  payoutMonth.month = 4   // Q1 → April
            case 4...6:  payoutMonth.month = 7   // Q2 → July
            case 7...9:  payoutMonth.month = 10  // Q3 → October
            case 10...12:
                payoutMonth.year = (comps.year ?? 0) + 1
                payoutMonth.month = 1             // Q4 → January next year
            default:
                payoutMonth.month = month
            }
            payoutMonth.day = 1
            guard let firstOfPayoutMonth = calendar.date(from: payoutMonth) else { return serviceDate }
            guard let lastDay = calendar.date(byAdding: .day, value: -1,
                to: calendar.date(byAdding: .month, value: 1, to: firstOfPayoutMonth) ?? firstOfPayoutMonth) else { return serviceDate }
            return lastDay
        }
    }
}
