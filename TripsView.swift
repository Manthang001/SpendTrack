import SwiftUI
import SwiftData
import Charts

struct TripsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            List {
                // Trip mode: start one here, or see / end the active one.
                Section {
                    if let active = trips.first(where: { $0.isActive }) {
                        NavigationLink {
                            TripDetailView(trip: active)
                        } label: {
                            ActiveTripBanner(trip: active)
                        }
                        Button("End trip", role: .destructive) {
                            ExpenseService.end(active, context: context)
                        }
                    } else {
                        Button {
                            showNew = true
                        } label: {
                            Label("Start a trip", systemImage: "airplane.departure")
                        }
                    }
                } footer: {
                    Text("While a trip is active, every payment (UPI or cash) is added to it automatically.")
                }

                if !trips.isEmpty {
                    Section("All trips") {
                        ForEach(trips) { trip in
                            NavigationLink {
                                TripDetailView(trip: trip)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(trip.name).font(.headline)
                                            if trip.isActive {
                                                Text("ACTIVE").font(.caption2.bold())
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(Theme.accent, in: Capsule())
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                        Text(trip.dateRangeText).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(trip.total.inr).font(.body.monospacedDigit())
                                }
                            }
                        }
                        .onDelete { idx in
                            for i in idx { context.delete(trips[i]) }
                            try? context.save()
                        }
                    }
                }
            }
            .navigationTitle("Trips")
            .sheet(isPresented: $showNew) { TripEditor(trip: nil) }
        }
    }
}

struct TripDetailView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Bindable var trip: Trip
    @State private var editing: Expense?
    @State private var addCash = false
    @State private var editTrip = false

    private var sorted: [Expense] { trip.expenses.sorted { $0.date > $1.date } }

    private var byCategory: [CategoryTotal] { CategoryTotal.make(from: trip.expenses, categories: categories) }

    private var days: Int {
        let end = trip.endDate ?? .now
        return max(1, (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: trip.startDate),
                                                       to: end).day ?? 0) + 1)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(trip.total.inr).font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("\(trip.dateRangeText) · \(trip.expenses.count) payments · \((trip.total / Double(days)).inr)/day")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let budget = trip.budget, budget > 0 {
                        ProgressView(value: min(trip.total, budget), total: budget)
                            .tint(trip.total > budget ? Theme.warning : Theme.accent)
                        Text(trip.total > budget ? "Over budget by \((trip.total - budget).inr)"
                                                 : "\((budget - trip.total).inr) left of \(budget.inr)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                if trip.isActive {
                    Button("End trip", role: .destructive) { ExpenseService.end(trip, context: context) }
                } else {
                    Button("Make this the active trip") { ExpenseService.setActive(trip, context: context) }
                }
                Button { addCash = true } label: { Label("Add cash payment to this trip", systemImage: "banknote") }
            }

            if !byCategory.isEmpty {
                Section("By category") {
                    CategoryDonut(totals: byCategory, categories: categories)
                        .frame(height: 180)
                    ForEach(Array(byCategory.enumerated()), id: \.element.id) { pair in
                        CategoryTotalRow(item: pair.element, categories: categories, grandTotal: trip.total,
                                         rank: pair.offset, count: byCategory.count)
                    }
                }
            }

            Section("Payments") {
                ForEach(sorted) { e in
                    Button { editing = e } label: { ExpenseRow(expense: e, categories: categories) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(trip.name)
        .toolbar { Button("Edit") { editTrip = true } }
        .sheet(item: $editing) { ExpenseEditor(expense: $0) }
        .sheet(isPresented: $addCash) { ExpenseEditor(expense: nil, defaultMethod: .cash, defaultTrip: trip) }
        .sheet(isPresented: $editTrip) { TripEditor(trip: trip) }
    }
}

struct TripEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let trip: Trip?

    @State private var name = ""
    @State private var start = Date()
    @State private var hasEnd = false
    @State private var end = Date()
    @State private var budget: Double?
    @State private var makeActive = true
    @State private var assignExisting = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Trip name (e.g. Goa Dec '26)", text: $name)
                DatePicker("Starts", selection: $start, displayedComponents: .date)
                Toggle("Has an end date", isOn: $hasEnd)
                if hasEnd {
                    DatePicker("Ends", selection: $end, in: start..., displayedComponents: .date)
                }
                HStack {
                    Text("Budget")
                    TextField("Optional", value: $budget, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                if trip == nil && !hasEnd {
                    Toggle("Make active now", isOn: $makeActive)
                }
                Toggle("Add payments already made in these dates", isOn: $assignExisting)
            }
            .navigationTitle(trip == nil ? "New Trip" : "Edit Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if let t = trip {
                    name = t.name; start = t.startDate; budget = t.budget
                    hasEnd = t.endDate != nil; end = t.endDate ?? .now
                    makeActive = t.isActive; assignExisting = false
                }
            }
        }
    }

    private func save() {
        let t = trip ?? {
            let n = Trip(name: name)
            context.insert(n)
            return n
        }()
        t.name = name.trimmingCharacters(in: .whitespaces)
        t.startDate = start
        t.endDate = hasEnd ? end : nil
        t.budget = (budget ?? 0) > 0 ? budget : nil
        if trip == nil && !hasEnd && makeActive {
            ExpenseService.setActive(t, context: context)
        } else if hasEnd {
            t.isActive = false
        }
        if assignExisting {
            let all = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
            for e in all where e.trip == nil && t.contains(e.date) { e.trip = t }
        }
        try? context.save()
        dismiss()
    }
}
