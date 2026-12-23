#!/usr/bin/env python3
"""Guard the conditional guarantee and additive invoice fee paths."""
from pathlib import Path

root = Path(__file__).resolve().parents[1] / "AnesPayTracker"
def read(path):
    return (root / path).read_text()

calc = read("Engine/CaseTimeCalculator.swift")
models = read("Model/Models.swift")
add = read("Views/Entry/AddShiftView.swift")
tracker = read("Views/Entry/CaseTrackerCard.swift")
wizard = read("Views/Setup/EmployerSetupWizard.swift")
builder = read("Engine/InvoiceBuilder.swift")
invoice = read("Engine/InvoiceMath.swift")
editor = read("Views/Invoices/InvoiceEditorView.swift")
report = read("Views/Report/ReportView.swift")
pdf = read("Views/Report/PDFReportGenerator.swift")
invoice_pdf = read("Views/Report/InvoicePDFGenerator.swift")
assert "caseMinutes > after * 60, caseMinutes < target * 60" in calc
assert "paid = max(paid, target * 60)" in calc
for field in ("caseRoundUpAfterHours", "caseRoundUpToHours"):
    assert models.count(f"var {field}: Int?") == 2
    assert f"roundUp{'After' if 'After' in field else 'To'}Hours: {field}" in models
    assert f"shift.{field} = effectiveRoundUp?" in add
    assert f"{field}: site.employer?.{field}" in tracker
    assert f"employer.{field} = paysCaseTimeOnly && usesCaseRoundUp" in wizard
assert "appliesRoundUp = shift.cases == nil ||" in add
assert "shift.basePay - actual" in builder
assert "legacyMinimumPresentation: true" in builder
assert invoice.count("var additionalFees: [InvoiceCharge]? = nil") == 2
assert "let charges = day.charges.map" in invoice # no extra fees in fingerprint
assert "$fees.element(fee)" in editor
assert "includedIDs.contains(id)" in editor
assert "snapshot(rows).totalCents" in editor
assert "day.additionalFees = assigned" in editor
assert "invoice.snapshot?.feeEarnings" in report
assert "fee.siteID != site.id" in report
assert "+ totalFees" in report
assert "fees: feeEarnings" in report
assert "grandTotal + fees.reduce" in pdf
assert "day.charges + (day.additionalFees ?? [])" in invoice_pdf
assert "document.snapshot.additionalFees" in invoice_pdf
print("Conditional guarantees and invoice fees verifier passed.")
