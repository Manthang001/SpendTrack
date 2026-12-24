import SwiftUI
import SwiftData
import Charts

// MARK: - Outings tab (one-day outings + multi-day trips)

struct TripsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @State private var newOuting = false
    @State private var newTrip = false

    private var active: Trip? { trips.first { $0.isActive } }
    private var outings: [Trip] { trips.filter(\.isOuting) }
    private var longTrips: [Trip] { trips.filter { !$0.isOuting } }

    /// Outings this month, for the little summary line.
    private var monthOutings: [Trip] {
        guard let month = Period.month.interval(offset: 0) else { return [] }
        return outings.filter { month.holds($0.startDate) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let active {
                    Section("Happening now") {
                        NavigationLink {
                            TripDetailView(trip: active)
                        } label: {
                            ActiveTripBanner(trip: active)
                        }
                        Button("End \(active.kindName.lowercased())", role: .destructive) {
                            ExpenseService.end(active, context: context)
                        }
                    }
                } else {
                    Section {
                        StartRow(icon: "figure.walk", title: "Start an outing",
                                 subtitle: "A day out with friends · ends by itself at midnight") {
                            newOuting = true
                        }
                        StartRow(icon: "airplane", title: "Start a trip",
                                 subtitle: "Several days away · you end it when you're back") {
                            newTrip = true
                        }
                    } footer: {
                        Text("While one is on, every payment you make (UPI or cash) is added to it automatically.")
                    }
                }

                if !monthOutings.isEmpty {
                    Section {
                        let spent = monthOutings.reduce(0) { $0 + $1.total }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("This month").font(.caption).foregroundStyle(.secondary)
                                Text("\(monthOutings.count) outing\(monthOutings.count == 1 ? "" : "s")")
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(spent.inr).monospacedDigit().bold()
                                Text("about \((spent / Double(monthOutings.count)).inr) each")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !outings.isEmpty {
                    Section("Outings") {
                        ForEach(outings) { trip in
                            NavigationLink { TripDetailView(trip: trip) } label: { TripRow(trip: trip) }
                        }
                        .onDelete { idx in delete(idx.map { outings[$0] }) }
                    }
                }

                if !longTrips.isEmpty {
                    Section("Trips") {
                        ForEach(longTrips) { trip in
                            NavigationLink { TripDetailView(trip: trip) } label: { TripRow(trip: trip) }
                        }
                        .onDelete { idx in delete(idx.map { longTrips[$0] }) }
                    }
                }
            }
            .pageHeader("Outings")
            .sheet(isPresented: $newOuting) { OutingEditor(outing: nil) }
            .sheet(isPresented: $newTrip) { TripEditor(trip: nil) }
            .onAppear { ExpenseService.closeFinishedOutings(context: context) }
        }
    }

    private func delete(_ items: [Trip]) {
        for t in items { context.delete(t) }
        try? context.save()
    }
}

private struct StartRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct TripRow: View {
    let trip: Trip

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: trip.icon)
                .font(.system(size: 15))
                .frame(width: 32, height: 32)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(trip.name).lineLimit(1)
                    if trip.isActive {
                        Text("NOW").font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                Text(trip.dateRangeText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if !trip.companions.isEmpty {
                    Text("with " + trip.companions.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Text(trip.total.inr).font(.body.monospacedDigit())
        }
    }
}

// MARK: - Details of one outing or trip

struct TripDetailView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Bindable var trip: Trip
    @State private var editing: Expense?
    @State private var addCash = false
    @State private var editTrip = false
    @State private var confirmSplit = false
    @State private var splitDoneCount: Int?

    private var sorted: [Expense] { trip.expenses.sorted { $0.date > $1.date } }
    private var byCategory: [CategoryTotal] { CategoryTotal.make(from: trip.expenses, categories: categories) }
    /// Full bills paid (before friends' shares).
    private var groupTotal: Double { trip.payments.reduce(0) { $0 + $1.amount } }
    private var unsplitCount: Int { trip.payments.filter { $0.splits.isEmpty }.count }

    private var days: Int {
        let end = trip.endDate ?? .now
        return max(1, (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: trip.startDate),
                                                       to: end).day ?? 0) + 1)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label(trip.kindName, systemImage: trip.icon)
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(trip.total.inr).font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(trip.isOuting
                         ? "\(trip.dateRangeText) · \(trip.payments.count) payments"
                         : "\(trip.dateRangeText) · \(trip.payments.count) payments · \((trip.total / Double(days)).inr)/day")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if abs(groupTotal - trip.total) > 0.5 {
                        Text("Group spent \(groupTotal.inr) · your share \(trip.total.inr)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !trip.companions.isEmpty {
                        Text("With " + trip.companions.joined(separator: ", "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let budget = trip.budget, budget > 0 {
                        ProgressView(value: min(trip.total, budget), total: budget)
                            .tint(trip.total > budget ? Theme.warning : Theme.accent)
                        Text(trip.total > budget ? "Over budget by \((trip.total - budget).inr)"
                                                 : "\((budget - trip.total).inr) left of \(budget.inr)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                if !trip.companions.isEmpty && unsplitCount > 0 {
                    Button {
                        confirmSplit = true
                    } label: {
                        Label("Split \(unsplitCount) payment\(unsplitCount == 1 ? "" : "s") equally with \(trip.companions.count) friend\(trip.companions.count == 1 ? "" : "s")",
                              systemImage: "person.2")
                    }
                }
                Button { addCash = true } label: {
                    Label("Add a cash payment to this \(trip.kindName.lowercased())", systemImage: "banknote")
                }
                if trip.isActive {
                    Button("End \(trip.kindName.lowercased())", role: .destructive) {
                        ExpenseService.end(trip, context: context)
                    }
                } else if !trip.isOuting {
                    Button("Make this the active trip") { ExpenseService.setActive(trip, context: context) }
                }
            } footer: {
                if let n = splitDoneCount {
                    Text("Split \(n) payment\(n == 1 ? "" : "s"). Friends' shares now show under Home → Friends owe you.")
                }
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
                if sorted.isEmpty {
                    Text("Nothing yet. Payments you make while this is on show up here.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(sorted) { e in
                    Button { editing = e } label: { ExpenseRow(expense: e, categories: categories) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(trip.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editTrip = true } }
        .confirmationDialog("Split equally?", isPresented: $confirmSplit, titleVisibility: .visible) {
            Button("Split with \(trip.companions.joined(separator: ", "))") {
                splitDoneCount = ExpenseService.splitEqually(trip, context: context)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each payment not split yet is shared equally between you and \(trip.companions.joined(separator: ", ")). You can change any of them afterwards.")
        }
        .sheet(item: $editing) { ExpenseEditor(expense: $0) }
        .sheet(isPresented: $addCash) { ExpenseEditor(expense: nil, defaultMethod: .cash, defaultTrip: trip) }
        .sheet(isPresented: $editTrip) {
            if trip.isOuting { OutingEditor(outing: trip) } else { TripEditor(trip: trip) }
        }
    }
}

// MARK: - Picking who's with you

struct CompanionsEditor: View {
    @Binding var people: [String]
    let suggestions: [String]
    @State private var newName = ""

    private var unused: [String] {
        suggestions.filter { s in !people.contains { $0.lowercased() == s.lowercased() } }.prefix(10).map { $0 }
    }

    var body: some View {
        ForEach(people, id: \.self) { name in
            Label(name, systemImage: "person")
        }
        .onDelete { people.remove(atOffsets: $0) }

        if !unused.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(unused, id: \.self) { name in
                        Button {
                            people.append(name)
                        } label: {
                            Label(name, systemImage: "plus")
                                .font(.caption)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Theme.tile, in: Capsule())
                                .foregroundStyle(Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        HStack {
            TextField("Add a name", text: $newName)
                .textInputAutocapitalization(.words)
                .onSubmit(add)
            Button("Add", action: add)
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !people.contains(where: { $0.lowercased() == name.lowercased() }) else { return }
        people.append(name)
        newName = ""
    }
}

// MARK: - Start / edit an outing

struct OutingEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let outing: Trip?

    @State private var name = ""
    @State private var companions: [String] = []
    @State private var budget: Double?
    @State private var known: [String] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. Dinner at Sector 17 (optional)", text: $name)
                        .textInputAutocapitalization(.sentences)
                } header: {
                    Text("Where are you going?")
                } footer: {
                    if outing == nil {
                        Text("Leave it empty to call it “Outing · \(Date.now.formatted(.dateTime.day().month(.abbreviated)))”.")
                    }
                }

                Section {
                    CompanionsEditor(people: $companions, suggestions: known)
                } header: {
                    Text("Who's with you?")
                } footer: {
                    Text("They're suggested first when you split a payment, and you can split the whole outing with them in one tap.")
                }

                Section("Budget") {
                    HStack {
                        Text("₹").foregroundStyle(.secondary)
                        TextField("Optional", value: $budget, format: .number)
                            .keyboardType(.decimalPad)
                    }
                }
            }
            .navigationTitle(outing == nil ? "New Outing" : "Edit Outing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(outing == nil ? "Start" : "Save", action: save).bold()
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                known = ExpenseService.knownPeople(context: context)
                if let o = outing {
                    name = o.name
                    companions = o.companions
                    budget = o.budget
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let cleanBudget = (budget ?? 0) > 0 ? budget : nil
        if let o = outing {
            if !name.trimmingCharacters(in: .whitespaces).isEmpty { o.name = name.trimmingCharacters(in: .whitespaces) }
            o.companions = companions
            o.budget = cleanBudget
            try? context.save()
        } else {
            ExpenseService.startOuting(name: name, companions: companions, budget: cleanBudget, context: context)
        }
        dismiss()
    }
}

// MARK: - Start / edit a multi-day trip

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
    @State private var companions: [String] = []
    @State private var known: [String] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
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
                Section("Who's coming?") {
                    CompanionsEditor(people: $companions, suggestions: known)
                }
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
                known = ExpenseService.knownPeople(context: context)
                if let t = trip {
                    name = t.name; start = t.startDate; budget = t.budget
                    hasEnd = t.endDate != nil; end = t.endDate ?? .now
                    makeActive = t.isActive; assignExisting = false
                    companions = t.companions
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
        t.companions = companions
        if trip == nil && !hasEnd && makeActive {
            ExpenseService.setActive(t, context: context)
        } else if hasEnd {
            t.isActive = false
        }
        if assignExisting {
            let all = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
            for e in all where e.trip == nil && e.kind == .expense && t.contains(e.date) { e.trip = t }
        }
        try? context.save()
        dismiss()
    }
}
