import SwiftUI
import SwiftData

/// Add a manual (cash / card / UPI) payment, or edit any existing one.
struct ExpenseEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]

    let expense: Expense?
    var defaultMethod: PaymentMethod = .cash
    var defaultTrip: Trip? = nil
    var defaultKind: TxKind = .expense

    @State private var amount: Double?
    @State private var payee = ""
    @State private var category: String?
    @State private var method: PaymentMethod = .cash
    @State private var date = Date()
    @State private var trip: Trip?
    @State private var note = ""
    @State private var loaded = false
    @State private var tripTouched = false
    @State private var kind: TxKind = .expense
    @State private var shares: [DraftShare] = []
    @State private var knownPeople: [String] = []
    @FocusState private var amountFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: Binding(get: { kind }, set: { kind = $0; category = nil })) {
                        ForEach(TxKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(expense?.isSettlement == true)
                    HStack {
                        Text(kind == .income ? "+₹" : "₹").font(.title.bold())
                            .foregroundStyle(kind == .income ? Theme.moneyIn : Theme.secondaryText)
                        TextField("0", value: $amount, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .focused($amountFocused)
                    }
                    Picker(kind == .income ? "Received via" : "Paid with", selection: $method) {
                        ForEach(PaymentMethod.allCases) { m in
                            Label(m.rawValue, systemImage: m.icon).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(kind == .income ? "Received from" : "Paid to") {
                    TextField(kind == .income ? "Person / source" : "Shop / person", text: $payee)
                        .textInputAutocapitalization(.words)
                }

                if expense?.isSettlement == true {
                    Section {
                        Label("This is a friend paying back a split. Open it from Home or the notification to change which split it settles.",
                              systemImage: "arrow.uturn.left")
                            .font(.callout)
                    }
                } else {
                    Section("Category") {
                        CategoryGrid(categories: categories.forKind(kind), selection: $category)
                            .padding(.vertical, 4)
                    }
                }

                if kind == .expense {
                    SplitEditorSection(total: amount ?? 0, shares: $shares, knownPeople: knownPeople)
                }

                Section {
                    DatePicker("When", selection: $date)
                        .onChange(of: date) { autoTrip() }
                    if kind == .expense {
                        TripPicker(trips: trips, selection: Binding(
                            get: { trip },
                            set: { trip = $0; tripTouched = true }))
                    }
                    TextField("Note (optional)", text: $note)
                }

                if let expense {
                    Section {
                        Button("Delete payment", role: .destructive) {
                            ExpenseService.delete(expense, context: context)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(expense == nil ? (kind == .income ? "Money Received" : "New \(method.rawValue) Payment")
                                            : (kind == .income ? "Edit Money Received" : "Edit Payment"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .bold()
                        .disabled((amount ?? 0) <= 0 || (category == nil && expense?.isSettlement != true))
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let e = expense {
            amount = e.amount
            payee = e.payee
            category = e.categoryName
            method = e.method
            date = e.date
            trip = e.trip
            note = e.note
            kind = e.kind
            shares = DraftShare.from(e)
            tripTouched = true
        } else {
            kind = defaultKind
            method = defaultMethod
            trip = defaultKind == .income ? nil : (defaultTrip ?? ExpenseService.trip(for: date, context: context))
            if defaultTrip != nil { tripTouched = true }
            amountFocused = true
        }
        knownPeople = ExpenseService.knownPeople(context: context)
    }

    /// If you back-date a cash payment, put it in whichever trip covered that day.
    private func autoTrip() {
        guard !tripTouched, kind == .expense else { return }
        trip = ExpenseService.trip(for: date, context: context)
    }

    private func save() {
        guard let amount, amount > 0 else { return }
        let e = expense ?? {
            let new = Expense(amount: amount, method: method)
            context.insert(new)
            return new
        }()
        e.amount = amount
        e.payee = payee.trimmingCharacters(in: .whitespaces)
        if !e.isSettlement { e.categoryName = category }
        e.method = method
        e.date = date
        e.note = note
        e.kind = kind
        if kind == .expense {
            e.trip = trip
            SplitSync.apply(shares, to: e, context: context)
        } else {
            e.trip = nil
            for share in Array(e.splits) { context.delete(share) }
        }
        try? context.save()
        dismiss()
    }
}
