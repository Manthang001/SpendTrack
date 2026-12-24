import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(Router.self) private var router
    @Query(filter: #Predicate<Expense> { $0.categoryName == nil }) private var pending: [Expense]
    @Query private var allTransactions: [Expense]
    @Environment(\.scenePhase) private var scenePhase

    /// This month's (received, spent), for the home-screen widget.
    private var monthTotals: (received: Double, spent: Double) {
        guard let month = Period.month.interval(offset: 0) else { return (0, 0) }
        let inMonth = allTransactions.filter { month.holds($0.date) }
        return (inMonth.reduce(0) { $0 + $1.income }, inMonth.reduce(0) { $0 + $1.spend })
    }

    /// Tapping + opens the add menu but keeps you on the current tab.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { router.tab },
            set: { newTab in
                if newTab == .add {
                    router.showAddChooser = true
                } else {
                    router.tab = newTab
                }
            })
    }

    var body: some View {
        @Bindable var router = router
        tabs
            .sheet(isPresented: $router.showAddChooser, onDismiss: {
                // Open the form only after the chooser has slid away, so the two sheets don't jump.
                if let next = router.pendingAdd {
                    router.pendingAdd = nil
                    router.startAdding(next.method, kind: next.kind)
                }
            }) {
                AddChooserSheet()
                    .presentationDetents([.height(390)])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
            }
            .sheet(item: $router.categorizeTarget) { ref in
                CategorizeSheet(uid: ref.id)
            }
            // Refresh the widget whenever this month's totals change, and when leaving the app.
            .task(id: "\(monthTotals.received)|\(monthTotals.spent)") {
                WidgetSync.publish(received: monthTotals.received, spent: monthTotals.spent)
            }
            .task { ExpenseService.closeFinishedOutings(context: DataStore.container.mainContext) }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    ExpenseService.closeFinishedOutings(context: DataStore.container.mainContext)
                }
                if scenePhase == .background {
                    WidgetSync.publish(received: monthTotals.received, spent: monthTotals.spent)
                }
            }
            .sheet(isPresented: $router.showAddExpense) {
                ExpenseEditor(expense: nil, defaultMethod: router.addMethod, defaultKind: router.addKind)
            }
            .sheet(isPresented: $router.showSettings) {
                SettingsView()
            }
    }

    /// iOS 18+: + uses the "search" slot, which iOS 26 shows as its own round button at the bottom right.
    /// iOS 17: + is simply the last tab (rightmost).
    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: tabSelection) {
                Tab("Home", systemImage: "house", value: AppTab.home) { HomeView() }
                    .badge(pending.count)
                Tab("History", systemImage: "list.bullet.rectangle", value: AppTab.history) { HistoryView() }
                Tab("Outings", systemImage: "figure.walk", value: AppTab.trips) { TripsView() }
                Tab("Insights", systemImage: "chart.bar", value: AppTab.insights) { InsightsView() }
                Tab("Add", systemImage: "plus", value: AppTab.add, role: .search) { Color.clear }
            }
        } else {
            TabView(selection: tabSelection) {
                HomeView()
                    .tabItem { Label("Home", systemImage: "house") }
                    .badge(pending.count)
                    .tag(AppTab.home)
                HistoryView()
                    .tabItem { Label("History", systemImage: "list.bullet.rectangle") }
                    .tag(AppTab.history)
                TripsView()
                    .tabItem { Label("Outings", systemImage: "figure.walk") }
                    .tag(AppTab.trips)
                InsightsView()
                    .tabItem { Label("Insights", systemImage: "chart.bar") }
                    .tag(AppTab.insights)
                Color.clear
                    .tabItem { Label("Add", systemImage: "plus.circle") }
                    .tag(AppTab.add)
            }
        }
    }
}

/// Small sheet that slides up from the + button.
struct AddChooserSheet: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private struct Option: Identifiable {
        let title: String
        let subtitle: String
        let icon: String
        let method: PaymentMethod
        let kind: TxKind
        var id: String { title }
    }

    private let options = [
        Option(title: "UPI payment", subtitle: "Paid with GPay, PhonePe…", icon: "qrcode", method: .upi, kind: .expense),
        Option(title: "Cash payment", subtitle: "Paid in cash", icon: "banknote", method: .cash, kind: .expense),
        Option(title: "Card payment", subtitle: "Debit or credit card", icon: "creditcard", method: .card, kind: .expense),
        Option(title: "Money received", subtitle: "Income or a friend paying you", icon: "arrow.down.circle", method: .upi, kind: .income),
        Option(title: "Cash ↔ UPI", subtitle: "ATM withdrawal, or swapping cash for UPI", icon: "arrow.left.arrow.right", method: .cash, kind: .transfer),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add")
                .font(.title3.bold())
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 6)
            ForEach(options) { option in
                Button {
                    router.pendingAdd = (option.method, option.kind)
                    dismiss()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: option.icon)
                            .font(.system(size: 17))
                            .frame(width: 36, height: 36)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.title).font(.body)
                            Text(option.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}
