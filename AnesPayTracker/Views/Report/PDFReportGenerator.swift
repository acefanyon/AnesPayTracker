import Foundation
import UIKit
import PDFKit

// MARK: - PDF Report Generator

struct PDFReportGenerator {
    
    func generate(
        shifts: [Shift],
        fees: [InvoiceFeeEarning] = [],
        startDate: Date,
        endDate: Date,
        employerFilter: String?,
        siteFilter: String?
    ) -> URL? {
        
        let pageWidth: CGFloat = 612  // US Letter
        let pageHeight: CGFloat = 792
        let margin: CGFloat = 48
        let contentWidth = pageWidth - margin * 2
        
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        
        let fileName = "AnesPay_Report_\(formatDate(startDate))_\(formatDate(endDate)).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        
        do {
            try renderer.writePDF(to: url) { context in
                var yOffset: CGFloat = margin
                
                context.beginPage()
                
                // MARK: Header
                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 24, weight: .bold),
                    .foregroundColor: UIColor.label
                ]
                let title = NSAttributedString(string: "Pay Report", attributes: titleAttrs)
                title.draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 36
                
                let subtitleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 14),
                    .foregroundColor: UIColor.secondaryLabel
                ]
                
                let dateRange = "\(formatFullDate(startDate)) – \(formatFullDate(endDate))"
                let subtitle = NSAttributedString(string: dateRange, attributes: subtitleAttrs)
                subtitle.draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 24
                
                if let emp = employerFilter {
                    let empStr = NSAttributedString(string: "Employer: \(emp)", attributes: subtitleAttrs)
                    empStr.draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                }
                if let site = siteFilter {
                    let siteStr = NSAttributedString(string: "Site: \(site)", attributes: subtitleAttrs)
                    siteStr.draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                }
                
                yOffset += 16
                
                // Divider
                UIColor.separator.setStroke()
                let line = UIBezierPath()
                line.move(to: CGPoint(x: margin, y: yOffset))
                line.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
                line.lineWidth = 0.5
                line.stroke()
                yOffset += 12

                var earnedBreakdown: [String: Decimal] = [:]
                func addEarned(_ label: String, _ amount: Decimal) {
                    guard amount > 0 else { return }
                    earnedBreakdown[label, default: 0] += amount
                }
                addEarned("Base Pay", shifts.reduce(0) { $0 + $1.basePay })
                for shift in shifts {
                    addEarned("On-Call Bonus", shift.onCallPay)
                    addEarned("Splash Bonus", shift.splashAmount ?? 0)
                    addEarned("Bonus Splash", shift.bonusSplashAmount ?? 0)
                    addEarned("Streak Bonus", shift.streakBonusAmount ?? 0)
                    for bonus in shift.customBonuses ?? [] {
                        addEarned(bonus.name, bonus.totalAmount)
                    }
                }
                for fee in fees { addEarned("Invoice fee: " + fee.charge.label, fee.amount) }
                let earnedRows = earnedBreakdown.map { ($0.key, $0.value) }
                    .sorted { lhs, rhs in
                        if lhs.0 == "Base Pay" { return true }
                        if rhs.0 == "Base Pay" { return false }
                        if lhs.0 == "Streak Bonus" { return true }
                        if rhs.0 == "Streak Bonus" { return false }
                        return lhs.0 < rhs.0
                    }
                if !earnedRows.isEmpty {
                    let sectionAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                        .foregroundColor: UIColor.label
                    ]
                    NSAttributedString(string: "EARNINGS BREAKDOWN", attributes: sectionAttrs)
                        .draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                    for (label, amount) in earnedRows {
                        if yOffset + 30 > pageHeight - margin { context.beginPage(); yOffset = margin }
                        NSAttributedString(string: label, attributes: subtitleAttrs)
                            .draw(in: CGRect(x: margin, y: yOffset, width: contentWidth - 120, height: 18))
                        NSAttributedString(string: amount.formatted(.currency(code: "USD")), attributes: subtitleAttrs)
                            .draw(in: CGRect(x: pageWidth - margin - 120, y: yOffset, width: 120, height: 18))
                        yOffset += 18
                    }
                    yOffset += 10
                    UIColor.separator.setStroke()
                    let breakdownLine = UIBezierPath()
                    breakdownLine.move(to: CGPoint(x: margin, y: yOffset))
                    breakdownLine.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
                    breakdownLine.lineWidth = 0.5
                    breakdownLine.stroke()
                    yOffset += 12
                }
                
                if yOffset + 50 > pageHeight - margin { context.beginPage(); yOffset = margin }
                // MARK: Table Header
                let cols: [(String, CGFloat, NSTextAlignment)] = [
                    ("Date", 72, .left),
                    ("Site", 120, .left),
                    ("Duration", 60, .right),
                    ("Base", 72, .right),
                    ("Bonuses", 60, .right),
                    ("Streak", 60, .right),
                    ("Total", 72, .right)
                ]
                
                let headerAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: UIColor.secondaryLabel
                ]
                
                var xOffset = margin
                for (label, width, align) in cols {
                    let str = NSAttributedString(string: label.uppercased(), attributes: headerAttrs)
                    let rect = CGRect(x: xOffset, y: yOffset, width: width, height: 18)
                    str.draw(in: applyAlignment(rect, alignment: align))
                    xOffset += width
                }
                yOffset += 22
                
                // MARK: Table Rows
                let rowAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12),
                    .foregroundColor: UIColor.label
                ]
                let rowBoldAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: UIColor.label
                ]
                let accentAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                    .foregroundColor: UIColor.systemBlue
                ]
                
                var totalBase: Decimal = 0
                var totalBonus: Decimal = 0
                var totalStreak: Decimal = 0
                var grandTotal: Decimal = 0
                
                for (i, shift) in shifts.enumerated() {
                    if yOffset > pageHeight - margin - 80 {
                        context.beginPage()
                        yOffset = margin
                    }
                    
                    // Alternate row background
                    if i % 2 == 0 {
                        let rowBg = UIBezierPath(rect: CGRect(x: margin - 4, y: yOffset - 2, width: contentWidth + 8, height: 22))
                        UIColor.systemGray6.setFill()
                        rowBg.fill()
                    }
                    
                    let rowValues: [(String, CGFloat, NSTextAlignment, [NSAttributedString.Key: Any])] = [
                        (formatShortDate(shift.date), 72, .left, rowAttrs),
                        ("\(shift.site?.name ?? "—")\(shift.hasStreakBonus ? " 🎯" : "")", 120, .left, rowBoldAttrs),
                        (durationText(shift), 60, .right, rowAttrs),
                        (shift.basePay.formatted(.currency(code: "USD")), 72, .right, rowAttrs),
                        (shift.bonusPay > 0 ? shift.bonusPay.formatted(.currency(code: "USD")) : "—", 60, .right, rowAttrs),
                        ((shift.streakBonusAmount ?? 0) > 0 ? (shift.streakBonusAmount!.formatted(.currency(code: "USD"))) : "—", 60, .right, rowAttrs),
                        (shift.totalPay.formatted(.currency(code: "USD")), 72, .right, accentAttrs)
                    ]
                    
                    xOffset = margin
                    for (val, width, align, attrs) in rowValues {
                        let str = NSAttributedString(string: val, attributes: attrs)
                        let rect = CGRect(x: xOffset, y: yOffset, width: width, height: 18)
                        str.draw(in: applyAlignment(rect, alignment: align))
                        xOffset += width
                    }
                    yOffset += 22
                    
                    totalBase += shift.basePay
                    totalBonus += shift.bonusPay
                    totalStreak += shift.streakBonusAmount ?? 0
                    grandTotal += shift.totalPay
                }
                
                if yOffset + 60 > pageHeight - margin { context.beginPage(); yOffset = margin }
                // MARK: Totals Row
                yOffset += 8
                UIColor.separator.setStroke()
                let totLine = UIBezierPath()
                totLine.move(to: CGPoint(x: margin, y: yOffset))
                totLine.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
                totLine.lineWidth = 0.5
                totLine.stroke()
                yOffset += 10
                
                let totAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: UIColor.label
                ]
                let totAccentAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: UIColor.systemBlue
                ]
                
                let totalsRow: [(String, CGFloat, NSTextAlignment, [NSAttributedString.Key: Any])] = [
                    (fees.isEmpty ? "TOTALS" : "SHIFT TOTAL", 72, .left, totAttrs),
                    ("", 120, .left, totAttrs),
                    ("", 60, .right, totAttrs),
                    (totalBase.formatted(.currency(code: "USD")), 72, .right, totAttrs),
                    (totalBonus > 0 ? totalBonus.formatted(.currency(code: "USD")) : "—", 60, .right, totAttrs),
                    (totalStreak > 0 ? totalStreak.formatted(.currency(code: "USD")) : "—", 60, .right, totAttrs),
                    (grandTotal.formatted(.currency(code: "USD")), 72, .right, totAccentAttrs)
                ]
                
                xOffset = margin
                for (val, width, align, attrs) in totalsRow {
                    let str = NSAttributedString(string: val, attributes: attrs)
                    let rect = CGRect(x: xOffset, y: yOffset, width: width, height: 20)
                    str.draw(in: applyAlignment(rect, alignment: align))
                    xOffset += width
                }
                yOffset += 40
                if !fees.isEmpty {
                    if yOffset + 45 > pageHeight - margin { context.beginPage(); yOffset = margin }
                    NSAttributedString(string: "ADDITIONAL INVOICE FEES", attributes: totAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 22
                    for fee in fees {
                        let description = "\(formatShortDate(fee.date)) · \(fee.invoiceNumber) · \(fee.charge.label)"
                        let width = contentWidth - 90
                        let height = max(22, ceil((description as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: rowAttrs, context: nil).height) + 6)
                        if yOffset + height > pageHeight - margin { context.beginPage(); yOffset = margin }
                        NSAttributedString(string: description, attributes: rowAttrs).draw(with: CGRect(x: margin, y: yOffset, width: width, height: height), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                        NSAttributedString(string: fee.amount.formatted(.currency(code: "USD")), attributes: rowAttrs).draw(in: applyAlignment(CGRect(x: margin + width, y: yOffset, width: 90, height: height), alignment: .right))
                        yOffset += height
                    }
                    if yOffset + 28 > pageHeight - margin { context.beginPage(); yOffset = margin }
                    let fullTotal = grandTotal + fees.reduce(Decimal(0)) { $0 + $1.amount }
                    NSAttributedString(string: "TOTAL EARNINGS", attributes: totAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                    NSAttributedString(string: fullTotal.formatted(.currency(code: "USD")), attributes: totAccentAttrs).draw(in: applyAlignment(CGRect(x: pageWidth - margin - 125, y: yOffset, width: 125, height: 24), alignment: .right))
                }

                // MARK: Footer
                let footerAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 10),
                    .foregroundColor: UIColor.tertiaryLabel
                ]
                let footer = NSAttributedString(
                    string: "Generated by AnesPay on \(formatFullDate(Date()))",
                    attributes: footerAttrs
                )
                footer.draw(at: CGPoint(x: margin, y: pageHeight - margin))
            }
            
            return url
        } catch {
            return nil
        }
    }
    
    func generateBonusPayoutReport(
        rows: [BonusPayoutRow],
        startDate: Date,
        endDate: Date,
        employerFilter: String?,
        siteFilter: String?
    ) -> URL? {
        let pageWidth: CGFloat = 612
        let pageHeight: CGFloat = 792
        let margin: CGFloat = 48
        let contentWidth = pageWidth - margin * 2
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        let fileName = "AnesPay_Bonus_Payout_Report_\(formatDate(startDate))_\(formatDate(endDate)).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        do {
            try renderer.writePDF(to: url) { context in
                var yOffset: CGFloat = margin
                context.beginPage()

                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 24, weight: .bold),
                    .foregroundColor: UIColor.label
                ]
                NSAttributedString(string: "Bonus Payout Report", attributes: titleAttrs)
                    .draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 36

                let subtitleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 14),
                    .foregroundColor: UIColor.secondaryLabel
                ]
                NSAttributedString(
                    string: "Payout Date Range: \(formatFullDate(startDate)) – \(formatFullDate(endDate))",
                    attributes: subtitleAttrs
                ).draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 24

                if let emp = employerFilter {
                    NSAttributedString(string: "Employer: \(emp)", attributes: subtitleAttrs)
                        .draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                }
                if let site = siteFilter {
                    NSAttributedString(string: "Site: \(site)", attributes: subtitleAttrs)
                        .draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                }

                yOffset += 16
                UIColor.separator.setStroke()
                let line = UIBezierPath()
                line.move(to: CGPoint(x: margin, y: yOffset))
                line.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
                line.lineWidth = 0.5
                line.stroke()
                yOffset += 12

                let bonusTypeTotals = Dictionary(grouping: rows) { row in
                    "\(row.bonusName) · \(row.schedule.shortLabel)"
                }
                .map { key, groupedRows in
                    (key, groupedRows.reduce(Decimal(0)) { $0 + $1.amount })
                }
                .sorted { $0.0 < $1.0 }

                if !bonusTypeTotals.isEmpty {
                    let sectionAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 12, weight: .bold),
                        .foregroundColor: UIColor.label
                    ]
                    NSAttributedString(string: "BREAKDOWN BY BONUS TYPE", attributes: sectionAttrs)
                        .draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20

                    for (label, amount) in bonusTypeTotals {
                        if yOffset > pageHeight - margin - 80 {
                            context.beginPage()
                            yOffset = margin
                        }
                        NSAttributedString(string: label, attributes: subtitleAttrs)
                            .draw(in: CGRect(x: margin, y: yOffset, width: contentWidth - 120, height: 18))
                        NSAttributedString(string: amount.formatted(.currency(code: "USD")), attributes: subtitleAttrs)
                            .draw(in: CGRect(x: pageWidth - margin - 120, y: yOffset, width: 120, height: 18))
                        yOffset += 18
                    }

                    yOffset += 10
                    UIColor.separator.setStroke()
                    let typeLine = UIBezierPath()
                    typeLine.move(to: CGPoint(x: margin, y: yOffset))
                    typeLine.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
                    typeLine.lineWidth = 0.5
                    typeLine.stroke()
                    yOffset += 12
                }

                let cols: [(String, CGFloat, NSTextAlignment)] = [
                    ("Payout Date", 78, .left),
                    ("Service", 58, .left),
                    ("Employer", 92, .left),
                    ("Site", 92, .left),
                    ("Bonus", 110, .left),
                    ("Schedule", 60, .left),
                    ("Amount", 74, .right)
                ]
                let headerAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 9, weight: .semibold),
                    .foregroundColor: UIColor.secondaryLabel
                ]
                var xOffset = margin
                for (label, width, align) in cols {
                    let str = NSAttributedString(string: label.uppercased(), attributes: headerAttrs)
                    let rect = CGRect(x: xOffset, y: yOffset, width: width, height: 18)
                    str.draw(in: applyAlignment(rect, alignment: align))
                    xOffset += width
                }
                yOffset += 22

                let rowAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 9),
                    .foregroundColor: UIColor.label
                ]
                let rowBoldAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 9, weight: .semibold),
                    .foregroundColor: UIColor.label
                ]
                let accentAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 10, weight: .bold),
                    .foregroundColor: UIColor.systemBlue
                ]
                var total: Decimal = 0

                for (i, row) in rows.enumerated() {
                    if yOffset > pageHeight - margin - 80 {
                        context.beginPage()
                        yOffset = margin
                    }
                    if i % 2 == 0 {
                        let rowBg = UIBezierPath(rect: CGRect(x: margin - 4, y: yOffset - 2, width: contentWidth + 8, height: 22))
                        UIColor.systemGray6.setFill()
                        rowBg.fill()
                    }
                    let values: [(String, CGFloat, NSTextAlignment, [NSAttributedString.Key: Any])] = [
                        (formatShortDate(row.payoutDate), 78, .left, rowAttrs),
                        (formatShortDate(row.serviceDate), 58, .left, rowAttrs),
                        (row.employerName, 92, .left, rowAttrs),
                        (row.siteName, 92, .left, rowAttrs),
                        (row.bonusName, 110, .left, rowBoldAttrs),
                        (row.schedule.shortLabel, 60, .left, rowAttrs),
                        (row.amount.formatted(.currency(code: "USD")), 74, .right, accentAttrs)
                    ]
                    xOffset = margin
                    for (val, width, align, attrs) in values {
                        let str = NSAttributedString(string: val, attributes: attrs)
                        let rect = CGRect(x: xOffset, y: yOffset, width: width, height: 18)
                        str.draw(in: applyAlignment(rect, alignment: align))
                        xOffset += width
                    }
                    yOffset += 22
                    total += row.amount
                }

                yOffset += 8
                UIColor.separator.setStroke()
                let totalLine = UIBezierPath()
                totalLine.move(to: CGPoint(x: margin, y: yOffset))
                totalLine.addLine(to: CGPoint(x: pageWidth - margin, y: yOffset))
                totalLine.lineWidth = 0.5
                totalLine.stroke()
                yOffset += 10

                let totalAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: UIColor.label
                ]
                let totalAccentAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: UIColor.systemBlue
                ]
                NSAttributedString(string: "TOTAL BONUS PAYOUTS", attributes: totalAttrs)
                    .draw(at: CGPoint(x: margin, y: yOffset))
                NSAttributedString(string: total.formatted(.currency(code: "USD")), attributes: totalAccentAttrs)
                    .draw(in: CGRect(x: pageWidth - margin - 120, y: yOffset, width: 120, height: 20))

                let footerAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 10),
                    .foregroundColor: UIColor.tertiaryLabel
                ]
                NSAttributedString(
                    string: "Generated by AnesPay on \(formatFullDate(Date()))",
                    attributes: footerAttrs
                ).draw(at: CGPoint(x: margin, y: pageHeight - margin))
            }
            return url
        } catch {
            return nil
        }
    }

    func generatePaycheckEstimatorReport(
        rows: [PaycheckAggregationRow],
        startDate: Date,
        endDate: Date,
        employerFilter: String?,
        siteFilter: String?
    ) -> URL? {
        let pageWidth: CGFloat = 612
        let pageHeight: CGFloat = 792
        let margin: CGFloat = 48
        let contentWidth = pageWidth - margin * 2
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight))
        let fileName = "AnesPay_Paycheck_Estimator_\(formatDate(startDate))_\(formatDate(endDate)).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        do {
            try renderer.writePDF(to: url) { context in
                var yOffset: CGFloat = margin
                context.beginPage()

                let titleAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 24, weight: .bold), .foregroundColor: UIColor.label]
                let subtitleAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: UIColor.secondaryLabel]
                let sectionAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: UIColor.label]
                let rowAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.label]
                let rowBoldAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: UIColor.label]
                let accentAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: UIColor.systemBlue]

                NSAttributedString(string: "Paycheck Estimator", attributes: titleAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 36
                NSAttributedString(string: "Paycheck Date Range: \(formatFullDate(startDate)) – \(formatFullDate(endDate))", attributes: subtitleAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 24
                if let emp = employerFilter {
                    NSAttributedString(string: "Employer: \(emp)", attributes: subtitleAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                }
                if let site = siteFilter {
                    NSAttributedString(string: "Site: \(site)", attributes: subtitleAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 20
                }
                yOffset += 16

                let total = rows.reduce(Decimal(0)) { $0 + $1.amount }
                NSAttributedString(string: "ESTIMATED TOTAL: \(total.formatted(.currency(code: "USD")))", attributes: sectionAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                yOffset += 24

                let componentTotals = Dictionary(grouping: rows, by: { $0.componentName })
                    .map { ($0.key, $0.value.reduce(Decimal(0)) { $0 + $1.amount }) }
                    .sorted { $0.0 < $1.0 }
                if !componentTotals.isEmpty {
                    NSAttributedString(string: "BREAKDOWN BY PAY COMPONENT", attributes: sectionAttrs).draw(at: CGPoint(x: margin, y: yOffset))
                    yOffset += 18
                    for (label, amount) in componentTotals {
                        NSAttributedString(string: label, attributes: subtitleAttrs).draw(in: CGRect(x: margin, y: yOffset, width: contentWidth - 120, height: 18))
                        NSAttributedString(string: amount.formatted(.currency(code: "USD")), attributes: subtitleAttrs).draw(in: CGRect(x: pageWidth - margin - 120, y: yOffset, width: 120, height: 18))
                        yOffset += 18
                    }
                    yOffset += 12
                }

                let cols: [(String, CGFloat, NSTextAlignment)] = [
                    ("Check", 72, .left), ("Worked", 58, .left), ("Employer", 88, .left),
                    ("Site", 80, .left), ("Component", 100, .left), ("Window", 72, .left), ("Amount", 74, .right)
                ]
                var xOffset = margin
                for (label, width, align) in cols {
                    NSAttributedString(string: label.uppercased(), attributes: sectionAttrs).draw(in: applyAlignment(CGRect(x: xOffset, y: yOffset, width: width, height: 18), alignment: align))
                    xOffset += width
                }
                yOffset += 22

                let sortedRows = rows.sorted { lhs, rhs in
                    if lhs.paycheckDate != rhs.paycheckDate { return lhs.paycheckDate < rhs.paycheckDate }
                    if lhs.serviceDate != rhs.serviceDate { return lhs.serviceDate < rhs.serviceDate }
                    return lhs.componentName < rhs.componentName
                }
                for (index, row) in sortedRows.enumerated() {
                    if yOffset > pageHeight - margin - 80 {
                        context.beginPage()
                        yOffset = margin
                    }
                    if index % 2 == 0 {
                        let rowBg = UIBezierPath(rect: CGRect(x: margin - 4, y: yOffset - 2, width: contentWidth + 8, height: 22))
                        UIColor.systemGray6.setFill()
                        rowBg.fill()
                    }
                    let window = "\(formatShortDate(row.aggregationStart))–\(formatShortDate(row.aggregationEnd))"
                    let values: [(String, CGFloat, NSTextAlignment, [NSAttributedString.Key: Any])] = [
                        (formatShortDate(row.paycheckDate), 72, .left, rowBoldAttrs),
                        (formatShortDate(row.serviceDate), 58, .left, rowAttrs),
                        (row.employerName, 88, .left, rowAttrs),
                        (row.siteName, 80, .left, rowAttrs),
                        (row.componentName, 100, .left, rowBoldAttrs),
                        (window, 72, .left, rowAttrs),
                        (row.amount.formatted(.currency(code: "USD")), 74, .right, accentAttrs)
                    ]
                    xOffset = margin
                    for (val, width, align, attrs) in values {
                        NSAttributedString(string: val, attributes: attrs).draw(in: applyAlignment(CGRect(x: xOffset, y: yOffset, width: width, height: 18), alignment: align))
                        xOffset += width
                    }
                    yOffset += 22
                }

                let footerAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.tertiaryLabel]
                NSAttributedString(string: "Generated by AnesPay on \(formatFullDate(Date()))", attributes: footerAttrs)
                    .draw(at: CGPoint(x: margin, y: pageHeight - margin))
            }
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Helpers
    
    private func applyAlignment(_ rect: CGRect, alignment: NSTextAlignment) -> CGRect {
        rect
    }
    
    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        return f.string(from: date)
    }
    
    private func formatShortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM/dd/yy"
        return f.string(from: date)
    }
    
    private func formatFullDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f.string(from: date)
    }
    
    private func durationText(_ shift: Shift) -> String {
        switch shift.payUnit {
        case .perDay: return shift.dayFraction?.label ?? "Full"
        case .perHour:
            return shift.compactHoursLabel
        }
    }
}
