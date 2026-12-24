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
                    Picker("Type", selection: Binding(get: { kind }, set: {
                        kind = $0
                        category = nil
                        if $0 == .transfer && method != .cash { method = .upi }
                    })) {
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
                    if kind == .transfer {
                        // method = where the money went
                        Picker("Direction", selection: $method) {
                            Text("UPI → Cash").tag(PaymentMethod.cash)
                            Text("Cash → UPI").tag(PaymentMethod.upi)
                        }
                        .pickerStyle(.segmented)
                    } else {
                        Picker(kind == .income ? "Received via" : "Paid with", selection: $method) {
                            ForEach(PaymentMethod.allCases) { m in
                                Label(m.rawValue, systemImage: m.icon).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    if kind == .transfer {
                        Text(method == .cash
                             ? "Money moved from your bank/UPI into cash, e.g. an ATM withdrawal, or a friend gave you cash and you sent them UPI."
                             : "Cash moved into your bank/UPI, e.g. a deposit, or you gave a friend cash and they sent you UPI.")
                    }
                }

                Section(kind == .income ? "Received from" : kind == .transfer ? "Where (optional)" : "Paid to") {
                    TextField(kind == .income ? "Person / source" : kind == .transfer ? "ATM, friend's name…" : "Shop / person",
                              text: $payee)
                        .textInputAutocapitalization(.words)
                }

                if kind == .transfer {
                    EmptyView()
                } else if expense?.isSettlement == true {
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
            .navigationTitle(kind == .transfer ? "Cash ↔ UPI"
                             : expense == nil ? (kind == .income ? "Money Received" : "New \(method.rawValue) Payment")
                             : (kind == .income ? "Edit Money Received" : "Edit Payment"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .bold()
                        .disabled((amount ?? 0) <= 0
                                  || (category == nil && expense?.isSettlement != true && kind != .transfer))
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
            trip = defaultKind == .expense ? (defaultTrip ?? ExpenseService.trip(for: date, context: context)) : nil
            if defaultTrip != nil { tripTouched = true }
            amountFocused = true
        }
        // Friends on the current outing/trip first, then everyone you've split with before.
        var people = trip?.companions ?? []
        for p in ExpenseService.knownPeople(context: context) where !people.contains(where: { $0.lowercased() == p.lowercased() }) {
            people.append(p)
        }
        knownPeople = people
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
        if !e.isSettlement { e.categoryName = (kind == .transfer) ? TxKind.transfer.rawValue : category }
        e.method = method
        e.date = date
        e.note = note
        e.kind = kind
        if kind == .expense {
            e.trip = trip
            SplitSync.apply(shares, to: e, context: context)
        } else {
            // money received and cash↔UPI swaps never belong to a trip and can't be split
            e.trip = nil
            for share in Array(e.splits) { context.delete(share) }
        }
        try? context.save()
        dismiss()
    }
}
