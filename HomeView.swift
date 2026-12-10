import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(Router.self) private var router
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(filter: #Predicate<Trip> { $0.isActive }) private var activeTrips: [Trip]

    @State private var editing: Expense?
    @State private var newMethod: PaymentMethod?
    @State private var showNewTrip = false

    private var pending: [Expense] { expenses.filter(\.isPending) }

    private func total(_ period: Period) -> Double {
        guard let iv = period.interval(offset: 0) else { return 0 }
        return expenses.filter { iv.contains($0.date) }.reduce(0) { $0 + $1.amount }
    }

    private var today: Double {
        expenses.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.amount }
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
                    Section("Needs a category (\(pending.count))") {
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
                    ForEach(expenses.prefix(15)) { e in
                        Button { editing = e } label: {
                            ExpenseRow(expense: e, categories: categories)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("SpendTrack")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { newMethod = .cash } label: { Label("Cash payment", systemImage: "banknote") }
                        Button { newMethod = .upi } label: { Label("UPI payment (manual)", systemImage: "qrcode") }
                        Button { newMethod = .card } label: { Label("Card payment", systemImage: "creditcard") }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                }
            }
            .sheet(item: $editing) { e in
                ExpenseEditor(expense: e)
            }
            .sheet(item: $newMethod) { m in
                ExpenseEditor(expense: nil, defaultMethod: m)
            }
            .sheet(isPresented: $showNewTrip) {
                TripEditor(trip: nil)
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
                Image(systemName: "airplane").foregroundStyle(.teal)
                Text(trip.name).font(.headline)
                Spacer()
                Text(trip.total.inr).font(.headline.monospacedDigit())
            }
            Text("Active since \(trip.startDate.formatted(.dateTime.day().month(.abbreviated))) · \(trip.expenses.count) payments")
                .font(.caption).foregroundStyle(.secondary)
            if let budget = trip.budget, budget > 0 {
                ProgressView(value: min(trip.total, budget), total: budget)
                    .tint(trip.total > budget ? .red : .teal)
                Text("\(trip.total.inr) of \(budget.inr) budget")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
