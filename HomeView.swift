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
    @State private var newMethod: PaymentMethod?
    @State private var showNewTrip = false
    @State private var showNewIncome = false

    private var pending: [Expense] { expenses.filter(\.isPending) }

    private func total(_ period: Period) -> Double {
        guard let iv = period.interval(offset: 0) else { return 0 }
        return expenses.filter { iv.contains($0.date) }.reduce(0) { $0 + $1.spend }
    }

    private var today: Double {
        expenses.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.spend }
    }

    private var receivedThisMonth: Double {
        guard let iv = Period.month.interval(offset: 0) else { return 0 }
        return expenses.filter { iv.contains($0.date) }.reduce(0) { $0 + $1.income }
    }

    private var owedToMe: Double { openShares.reduce(0) { $0 + $1.amount } }

    private var addMenu: some View {
        Menu {
            Button { newMethod = .cash } label: { Label("Cash payment", systemImage: "banknote") }
            Button { newMethod = .upi } label: { Label("UPI payment (manual)", systemImage: "qrcode") }
            Button { newMethod = .card } label: { Label("Card payment", systemImage: "creditcard") }
            Divider()
            Button { showNewIncome = true } label: { Label("Money received", systemImage: "arrow.down.circle") }
        } label: {
            Image(systemName: "plus.app")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Totals
                Section {
                    // Instagram-style header: bold name on the left, + on the right, no bar behind it.
                    HStack {
                        Text("SpendTrack")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        Spacer()
                        addMenu
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 2, bottom: 12, trailing: 2))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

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
                            .foregroundStyle(Theme.moneyIn)
                        Spacer()
                        Text(receivedThisMonth.inr).monospacedDigit()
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
                                .foregroundStyle(owedToMe > 0 ? Color.white : Theme.secondaryText)
                        }
                    }
                } footer: {
                    Text("Spending totals count only your share of split payments.")
                }

                // Trip
                Section {
                    if let trip = activeTrips.first {
                        NavigationLink {
                            TripDetailView(trip: trip)
                        } label: {
                            ActiveTripBanner(trip: trip)
                        }
                        Button("End trip", role: .destructive) {
                            ExpenseService.end(trip, context: context)
                        }
                    } else {
                        Button {
                            showNewTrip = true
                        } label: {
                            Label("Start a trip", systemImage: "airplane.departure")
                        }
                    }
                } header: {
                    Text("Trip mode")
                } footer: {
                    if activeTrips.isEmpty {
                        Text("While a trip is active, every payment (UPI or cash) is added to it automatically.")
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
                                               description: Text("Set up the Shortcuts automation in Settings, or tap + to add one."))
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
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $editing) { e in
                ExpenseEditor(expense: e)
            }
            .sheet(item: $newMethod) { m in
                ExpenseEditor(expense: nil, defaultMethod: m)
            }
            .sheet(isPresented: $showNewTrip) {
                TripEditor(trip: nil)
            }
            .sheet(isPresented: $showNewIncome) {
                ExpenseEditor(expense: nil, defaultMethod: .upi, defaultKind: .income)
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
        .background(Color(hex: "#1C1C1C"), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke, lineWidth: 0.5))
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
                    .tint(.white)
                Text("\(trip.total.inr) of \(budget.inr) budget")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
