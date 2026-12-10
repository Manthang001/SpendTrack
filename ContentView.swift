import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(Router.self) private var router
    @Query(filter: #Predicate<Expense> { $0.categoryName == nil }) private var pending: [Expense]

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
        .sheet(isPresented: $router.showAddExpense) {
            ExpenseEditor(expense: nil, defaultMethod: router.addMethod)
        }
    }
}
