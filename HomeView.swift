import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(Router.self) private var router
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(filter: #Predicate<Trip> { $0.isActive }) private var activeTrips: [Trip]

    @Query(filter: #Predicate<SplitShare> { !$0.isSettled }) private var openShares: [SplitShare]

    @State private var editing: Expense?

    private var pending: [Expense] { expenses.filter(\.isPending) }

    private func total(_ period: Period) -> Double {
        guard let iv = period.interval(offset: 0) else { return 0 }
        return expenses.filter { iv.holds($0.date) }.reduce(0) { $0 + $1.spend }
    }

    private var today: Double {
        expenses.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.spend }
    }

    private var receivedThisMonth: Double {
        guard let iv = Period.month.interval(offset: 0) else { return 0 }
        return expenses.filter { iv.holds($0.date) }.reduce(0) { $0 + $1.income }
    }

    private var owedToMe: Double { openShares.reduce(0) { $0 + $1.amount } }

    var body: some View {
        NavigationStack {
            List {
                // Totals
                Section {
                    HStack(spacing: 10) {
                        StatCard(title: "Today", value: today)
                        StatCard(title: "This week", value: total(.week))
                        StatCard(title: "This month", value: total(.month))
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                // Money in and splits
                Section {
                    HStack {
                        Label("Received this month", systemImage: "arrow.down.circle")
                        Spacer()
                        Text(receivedThisMonth.inr).monospacedDigit()
                            .foregroundStyle(receivedThisMonth > 0 ? Theme.moneyIn : Theme.secondaryText)
                    }
                    HStack {
                        Label("Net this month", systemImage: "plusminus.circle")
                        Spacer()
                        let net = receivedThisMonth - total(.month)
                        Text((net >= 0 ? "+" : "−") + abs(net).inr)
                            .monospacedDigit()
                            .foregroundStyle(net >= 0 ? Theme.moneyIn : Theme.warning)
                    }
                    NavigationLink {
                        SplitsView()
                    } label: {
                        HStack {
                            Label("Friends owe you", systemImage: "person.2")
                            Spacer()
                            Text(owedToMe.inr).monospacedDigit()
                                .foregroundStyle(owedToMe > 0 ? Color.primary : Theme.secondaryText)
                        }
                    }
                } footer: {
                    Text("Spending totals count only your share of split payments.")
                }

                // Active trip only (starting a trip lives on the Trips tab)
                if let trip = activeTrips.first {
                    Section("Current trip") {
                        NavigationLink {
                            TripDetailView(trip: trip)
                        } label: {
                            ActiveTripBanner(trip: trip)
                        }
                    }
                }

                // Needs category
                if !pending.isEmpty {
                    Section("Needs your input (\(pending.count))") {
                        ForEach(pending) { e in
                            Button {
                                router.categorize(e.uid)
                            } label: {
                                ExpenseRow(expense: e, categories: categories)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Recent
                Section("Recent") {
                    if expenses.isEmpty {
                        ContentUnavailableView("No payments yet",
                                               systemImage: "indianrupeesign.circle",
                                               description: Text("Set up the Shortcuts automation in Settings, or tap + below to add one."))
                    }
                    ForEach(expenses.prefix(5)) { e in
                        Button { editing = e } label: {
                            ExpenseRow(expense: e, categories: categories)
                        }
                        .buttonStyle(.plain)
                    }
                    if !expenses.isEmpty {
                        Button {
                            router.tab = .history
                        } label: {
                            HStack {
                                Text("See all")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            // Our own header so the title and the gear sit on the same line, right under the status bar.
            .contentMargins(.top, 4, for: .scrollContent)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(alignment: .center) {
                    Text("SpendTrack")
                        .font(.largeTitle.bold())
                    Spacer()
                    Button {
                        router.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 40, height: 40)
                            .background(Color(.tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Settings")
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 8)
                .background(Color(.systemGroupedBackground))
            }
            .sheet(item: $editing) { e in
                ExpenseEditor(expense: e)
            }
        }
    }
}

struct StatCard: View {
    let title: String
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.inr)
                .font(.headline.monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ActiveTripBanner: View {
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "airplane")
                Text(trip.name).font(.headline)
                Spacer()
                Text(trip.total.inr).font(.headline.monospacedDigit())
            }
            Text("Active since \(trip.startDate.formatted(.dateTime.day().month(.abbreviated))) · \(trip.expenses.count) payments")
                .font(.caption).foregroundStyle(.secondary)
            if let budget = trip.budget, budget > 0 {
                ProgressView(value: min(trip.total, budget), total: budget)
                    .tint(trip.total > budget ? Theme.warning : Theme.accent)
                Text("\(trip.total.inr) of \(budget.inr) budget")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
