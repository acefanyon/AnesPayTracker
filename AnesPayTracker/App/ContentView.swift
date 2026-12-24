import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Query private var employers: [Employer]
    
    @State private var showSetupWizard = false
    @State private var showAddShift = false
    @State private var selectedTab: AppTab = .today
    
    var body: some View {
        Group {
            if employers.isEmpty {
                WelcomeView(showSetupWizard: $showSetupWizard)
            } else {
                mainContent
            }
        }
        .modifier(CaseStatus(tab: $selectedTab))
        #if DEBUG
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-PreviewDark") ? .dark : nil)
        #endif
        .sheet(isPresented: $showSetupWizard) {
            EmployerSetupWizard()
        }
        .sheet(isPresented: $showAddShift) {
            AddShiftView()
        }
        // Invoice reminders are local notifications planned from the data,
        // so rebuild them whenever the app opens or is left.
        .onChange(of: scenePhase) { _, phase in
            #if DEBUG
            guard !ProcessInfo.processInfo.arguments.contains("presentation") else { return }
            #endif
            guard phase == .active || phase == .background else { return }
            Task { await InvoiceNotificationScheduler.reschedule(context: modelContext) }
        }
    }
    
    private var mainContent: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem { Label("Today", systemImage: "sun.max.fill") }
                .tag(AppTab.today)
            CalendarView()
                .tabItem { Label("Schedule", systemImage: "calendar") }
                .tag(AppTab.schedule)
            AdminView()
                .tabItem { Label("Admin", systemImage: "tray.full.fill") }
                .tag(AppTab.admin)
        }
        .environment(\.addShift, { showAddShift = true })
        .tint(Color.accent)
    }
}

enum AppTab: Hashable {
    case today, schedule, admin
}

private struct AdminView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Billing") {
                    NavigationLink {
                        InvoiceListView()
                    } label: {
                        AdminRow("Invoices", "Create, share and track payments", "doc.text.fill", .teal)
                    }
                    .accessibilityIdentifier("admin.invoices")
                    NavigationLink {
                        PayPeriodView()
                    } label: {
                        AdminRow("Pay Periods", "Review shifts and reconcile pay", "calendar.badge.clock", .indigo)
                    }
                }
                Section("Reports & PDF export") {
                    ForEach(ReportMode.allCases, id: \.self) { mode in
                        NavigationLink {
                            ReportView(reportMode: mode)
                        } label: {
                            switch mode {
                            case .earnings:
                                AdminRow(mode.rawValue, "Shifts and fees by service date", "chart.bar.fill", .blue)
                            case .bonusPayouts:
                                AdminRow(mode.rawValue, "Bonuses by payout date", "star.fill", .orange)
                            case .paycheckEstimator:
                                AdminRow(mode.rawValue, "Projected pay by check date", "banknote.fill", .green)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Admin")
            .settingsButton()
        }
    }
}

private struct AdminRow: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color

    init(_ title: String, _ detail: String, _ symbol: String, _ color: Color) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func settingsButton() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
    }
}

struct WelcomeView: View {
    @Binding var showSetupWizard: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.largeTitle).foregroundStyle(Color.accent)
                Text("AnesPay").font(.largeTitle.bold())
                Text("From your first case to payday.")
                    .font(.title2).foregroundStyle(.secondary)
                AdminRow("Today", "Time cases and log your shifts.", "sun.max.fill", .orange)
                AdminRow("Schedule", "Review your month or plan a week.", "calendar", .blue)
                AdminRow("Admin", "Check pay and send invoices.", "tray.full.fill", .teal)
            }
            .padding(28)
        }
        .safeAreaInset(edge: .bottom) {
            Button { showSetupWizard = true } label: {
                Text("Set Up Employer").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding()
        }
    }
}

// MARK: - Add Shift Toolbar Button

/// Opens the app-wide Add Shift sheet owned by ContentView. Shift-related tabs
/// put it in their navigation bar instead of a floating button that covers
/// content.
private struct AddShiftActionKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var addShift: () -> Void {
        get { self[AddShiftActionKey.self] }
        set { self[AddShiftActionKey.self] = newValue }
    }
}

private struct AddShiftToolbarModifier: ViewModifier {
    @Environment(\.addShift) private var addShift

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: addShift) {
                    Label("Add Shift", systemImage: "plus")
                }
                .accessibilityLabel("Add Shift")
            }
        }
    }
}

extension View {
    func addShiftToolbarButton() -> some View {
        modifier(AddShiftToolbarModifier())
    }
}

// MARK: - Shared Bindings

extension Binding {
    /// A binding to one element of an Identifiable array, looked up by ID
    /// instead of index. `ForEach($array)` bindings are index-based and crash
    /// ("Index out of range") when rows are removed while their controls are
    /// still updating. This one can't: after the element is removed, reads
    /// return its last known value and writes are ignored.
    func element<Element: Identifiable>(_ element: Element) -> Binding<Element> where Value == [Element] {
        let id = element.id
        return Binding<Element>(
            get: { self.wrappedValue.first { $0.id == id } ?? element },
            set: { newValue in
                guard let index = self.wrappedValue.firstIndex(where: { $0.id == id }) else { return }
                self.wrappedValue[index] = newValue
            }
        )
    }
}

// MARK: - Shared Modal Controls

struct ModalCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Close", systemImage: "xmark")
        }
        .accessibilityLabel("Close")
    }
}

struct ModalCancelButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .cancel, action: action) {
            Label("Cancel", systemImage: "xmark")
        }
        .accessibilityLabel("Cancel")
    }
}

struct ModalBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Back", systemImage: "chevron.left")
        }
        .accessibilityLabel("Back")
    }
}

struct ModalSaveButton: View {
    let title: String
    var systemImage: String = "checkmark"
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .font(.body.bold())
        .disabled(isDisabled)
        .accessibilityLabel(title)
    }
}

struct ModalFooterButton: View {
    let title: String
    let systemImage: String
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.body.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isDisabled)
    }
}
