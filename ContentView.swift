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

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
                .badge(pending.count)
                .tag(AppTab.home)
            HistoryView()
                .tabItem { Label("History", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.history)
            TripsView()
                .tabItem { Label("Trips", systemImage: "airplane") }
                .tag(AppTab.trips)
            InsightsView()
                .tabItem { Label("Insights", systemImage: "chart.pie") }
                .tag(AppTab.insights)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gear") }
                .tag(AppTab.settings)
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
            ExpenseEditor(expense: nil, defaultMethod: router.addMethod)
        }
    }
}
