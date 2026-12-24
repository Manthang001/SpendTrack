import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(Router.self) private var router
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(filter: #Predicate<Trip> { $0.isActive }) private var activeTrips: [Trip]

    @Query(filter: #Predicate<SplitShare> { !$0.isSettled }) private var openShares: [SplitShare]
    @Query(filter: #Predicate<SplitShare> { $0.isSettled }) private var settledShares: [SplitShare]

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

    /// This month's money in/out of cash vs bank (UPI/card).
    private var monthFlow: MoneyFlow {
        guard let iv = Period.month.interval(offset: 0) else { return MoneyFlow() }
        return MoneyFlow.compute(expenses.filter { iv.holds($0.date) },
                                 manualRepayments: settledShares.filter { iv.holds($0.settledAt ?? .distantPast) })
    }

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
                    NavigationLink {
                        if let month = Period.month.interval(offset: 0) {
                            ReceivedListView(interval: month, title: "Received this month")
                        }
                    } label: {
                        HStack {
                            Label("Received this month", systemImage: "arrow.down.circle")
                            Spacer()
                            Text(receivedThisMonth.inr).monospacedDigit()
                                .foregroundStyle(receivedThisMonth > 0 ? Theme.moneyIn : Theme.secondaryText)
                        }
                    }
                    HStack {
                        Label("Net this month", systemImage: "plusminus.circle")
                        Spacer()
                        let net = receivedThisMonth - total(.month)
                        Text((net >= 0 ? "+" : "−") + abs(net).inr)
                            .monospacedDigit()
                            .foregroundStyle(net >= 0 ? Theme.moneyIn : Theme.warning)
                    }
                    PocketsRow(flow: monthFlow)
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
                    Section("Happening now") {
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
            .pageHeader("SpendTrack") {
                Button {
                    router.showSettings = true
                } label: {
                    HeaderIcon(systemImage: "gearshape")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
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
                Image(systemName: trip.icon)
                Text(trip.name).font(.headline)
                Spacer()
                Text(trip.total.inr).font(.headline.monospacedDigit())
            }
            Text(trip.isOuting
                 ? "Since \(trip.startDate.formatted(.dateTime.hour().minute())) · \(trip.payments.count) payments"
                 : "Since \(trip.startDate.formatted(.dateTime.day().month(.abbreviated))) · \(trip.payments.count) payments")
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

/// Cash vs UPI/bank for the month: how much each "pocket" gained or lost.
struct PocketsRow: View {
    let flow: MoneyFlow

    var body: some View {
        HStack(spacing: 0) {
            pocket("Cash", icon: "banknote", net: flow.cashNet)
            Divider().frame(height: 34).padding(.horizontal, 12)
            pocket("UPI & bank", icon: "building.columns", net: flow.bankNet)
        }
        .padding(.vertical, 2)
    }

    private func pocket(_ title: String, icon: String, net: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text((net >= 0 ? "+" : "−") + abs(net).inr)
                .monospacedDigit()
                .foregroundStyle(net >= 0 ? Theme.moneyIn : Theme.warning)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Everything received in a period (income and friends paying you back), day by day.
struct ReceivedListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    let interval: DateInterval
    let title: String
    @State private var editing: Expense?

    private var items: [Expense] { expenses.filter { $0.isIncome && interval.holds($0.date) } }
    private var income: Double { items.reduce(0) { $0 + $1.income } }
    private var repaid: Double { items.filter(\.isSettlement).reduce(0) { $0 + $1.amount } }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Income").foregroundStyle(.secondary)
                    Spacer()
                    Text("+" + income.inr).font(.title3.bold().monospacedDigit()).foregroundStyle(Theme.moneyIn)
                }
                if repaid > 0 {
                    HStack {
                        Text("Friends paid back").foregroundStyle(.secondary)
                        Spacer()
                        Text(repaid.inr).monospacedDigit()
                    }
                }
            } footer: {
                if repaid > 0 {
                    Text("Paybacks aren't counted as income, since that money was yours to begin with.")
                }
            }
            DaySections(items: items, categories: categories,
                        onTap: { editing = $0 },
                        onDelete: { ExpenseService.delete($0, context: context) })
            if items.isEmpty {
                ContentUnavailableView("Nothing received yet", systemImage: "arrow.down.circle")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { ExpenseEditor(expense: $0) }
    }
}
