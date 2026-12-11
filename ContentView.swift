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
        TabView(selection: tabSelection) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
                .badge(pending.count)
                .tag(AppTab.home)
            HistoryView()
                .tabItem { Label("History", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.history)
            Color.clear
                .tabItem { Label("Add", systemImage: "plus.circle.fill") }
                .tag(AppTab.add)
            TripsView()
                .tabItem { Label("Trips", systemImage: "airplane") }
                .tag(AppTab.trips)
            InsightsView()
                .tabItem { Label("Insights", systemImage: "chart.pie") }
                .tag(AppTab.insights)
        }
        .confirmationDialog("Add", isPresented: $router.showAddChooser, titleVisibility: .hidden) {
            Button("UPI payment") { router.startAdding(.upi) }
            Button("Cash payment") { router.startAdding(.cash) }
            Button("Card payment") { router.startAdding(.card) }
            Button("Money received") { router.startAdding(.upi, kind: .income) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $router.categorizeTarget) { ref in
            CategorizeSheet(uid: ref.id)
        }
        // Refresh the widget whenever this month's totals change, and when leaving the app.
        .task(id: "\(monthTotals.received)|\(monthTotals.spent)") {
            WidgetSync.publish(received: monthTotals.received, spent: monthTotals.spent)
        }
        .onChange(of: scenePhase) {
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
}
