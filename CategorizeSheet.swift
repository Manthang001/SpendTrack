import SwiftUI
import SwiftData

/// The "what was this payment for?" screen shown right after a UPI payment.
struct CategorizeSheet: View {
    @Query private var matches: [Expense]

    init(uid: UUID) {
        _matches = Query(filter: #Predicate<Expense> { $0.uid == uid })
    }

    var body: some View {
        if let expense = matches.first {
            CategorizeForm(expense: expense)
        } else {
            ContentUnavailableView("Payment not found", systemImage: "questionmark.circle")
        }
    }
}

private struct CategorizeForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]

    @Bindable var expense: Expense
    @State private var kind: TxKind = .expense
    @State private var category: String?
    @State private var payee: String = ""
    @State private var note: String = ""
    @State private var trip: Trip?
    @State private var remember = true
    @State private var showRaw = false
    @State private var loaded = false
    // Splits (money out)
    @State private var shares: [DraftShare] = []
    @State private var knownPeople: [String] = []
    // Repayments (money in)
    @State private var isRepayment = false
    @State private var openShares: [SplitShare] = []
    @State private var selectedShares: Set<UUID> = []

    private var canSave: Bool {
        if kind == .income && isRepayment { return !selectedShares.isEmpty }
        return category != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 4) {
                        Text(kind == .income ? "+\(expense.amount.inr)" : expense.amount.inr)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(kind == .income ? Theme.moneyIn : Color.primary)
                        Text(expense.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let vpa = expense.payeeVPA {
                            Text(vpa).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Section(kind == .income ? "Received from" : "Paid to") {
                    TextField(kind == .income ? "Who sent it?" : "Who did you pay?", text: $payee)
                        .textInputAutocapitalization(.words)
                }

                if kind == .income {
                    Section {
                        Picker("What is this?", selection: $isRepayment) {
                            Text("Income").tag(false)
                            Text("Friend paying back").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if isRepayment {
                        RepaymentPicker(credit: expense, openShares: openShares, selected: $selectedShares)
                    } else {
                        Section("Category") {
                            CategoryGrid(categories: categories.incomeOnly, selection: $category)
                                .padding(.vertical, 4)
                        }
                    }
                } else {
                    Section("Category") {
                        CategoryGrid(categories: categories.spending, selection: $category)
                            .padding(.vertical, 4)
                    }
                    SplitEditorSection(total: expense.amount, shares: $shares, knownPeople: knownPeople)
                }

                Section {
                    TextField("Note (optional)", text: $note)
                    if kind == .expense {
                        TripPicker(trips: trips, selection: $trip)
                    }
                    if !(kind == .income && isRepayment) {
                        Toggle("Remember for this person next time", isOn: $remember)
                    }
                }

                Section {
                    Picker("Type", selection: Binding(get: { kind }, set: { kind = $0; category = nil })) {
                        ForEach(TxKind.paymentKinds) { Text($0.rawValue).tag($0) }
                    }
                } footer: {
                    Text("Change this if the SMS was read the wrong way round.")
                }

                if let raw = expense.rawMessage {
                    Section {
                        DisclosureGroup("Original SMS", isExpanded: $showRaw) {
                            Text(raw).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }

                Section {
                    Button("Not a real transaction – delete", role: .destructive) {
                        ExpenseService.delete(expense, context: context)
                        dismiss()
                    }
                }
            }
            .navigationTitle(kind == .income ? "Money received" : "What was this for?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.large])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        kind = expense.kind
        payee = expense.payee
        note = expense.note
        trip = expense.trip
        category = expense.isSettlement ? nil : expense.categoryName
        shares = DraftShare.from(expense)
        var people = expense.trip?.companions ?? []
        for p in ExpenseService.knownPeople(context: context) where !people.contains(where: { $0.lowercased() == p.lowercased() }) {
            people.append(p)
        }
        knownPeople = people
        // Shares this credit already pays back, then everything still owed.
        openShares = expense.settledShares + ExpenseService.openShares(matching: expense, context: context)
        selectedShares = Set(expense.settledShares.map(\.uid))
        isRepayment = expense.isSettlement

        // Suggest what you chose last time for this person/UPI ID.
        if category == nil, let rule = ExpenseService.rule(for: expense, context: context),
           categories.named(rule.categoryName)?.isIncome == expense.isIncome {
            category = rule.categoryName
            if payee.isEmpty { payee = rule.payeeName }
        }

        // Money in that matches what a friend owes (same amount or same name): guess it's a repayment.
        if expense.isIncome && !expense.isSettlement && category == nil, let best = openShares.first {
            let name = best.personName.lowercased()
            let payer = expense.payee.lowercased()
            let nameMatch = !payer.isEmpty && !name.isEmpty && (payer.contains(name) || name.contains(payer))
            if abs(best.amount - expense.amount) < 0.5 || nameMatch {
                isRepayment = true
                selectedShares = [best.uid]
            }
        }
    }

    private func save() {
        expense.payee = payee.trimmingCharacters(in: .whitespaces)
        expense.note = note
        expense.kind = kind

        // Undo any earlier repayment link before re-saving.
        if expense.isSettlement && !(kind == .income && isRepayment) {
            for share in Array(expense.settledShares) { ExpenseService.unsettle(share, context: context) }
            expense.isSettlement = false
        }

        switch kind {
        case .expense:
            expense.categoryName = category
            expense.trip = trip
            SplitSync.apply(shares, to: expense, context: context)
            if remember { ExpenseService.remember(expense, context: context) }
        case .transfer:
            expense.categoryName = TxKind.transfer.rawValue
            expense.trip = nil
        case .income:
            expense.trip = nil
            for share in Array(expense.splits) { context.delete(share) }
            if isRepayment {
                for share in Array(expense.settledShares) where !selectedShares.contains(share.uid) {
                    ExpenseService.unsettle(share, context: context)
                }
                let chosen = openShares.filter { selectedShares.contains($0.uid) }
                ExpenseService.settle(chosen, with: expense, context: context)
            } else {
                expense.categoryName = category
                if remember { ExpenseService.remember(expense, context: context) }
            }
        }
        try? context.save()
        dismiss()
    }
}
