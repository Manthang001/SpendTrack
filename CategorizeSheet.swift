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
    @State private var category: String?
    @State private var payee: String = ""
    @State private var note: String = ""
    @State private var trip: Trip?
    @State private var remember = true
    @State private var showRaw = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 4) {
                        Text(expense.amount.inr)
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                        Text(expense.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let vpa = expense.payeeVPA {
                            Text(vpa).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Section("Paid to") {
                    TextField("Who did you pay?", text: $payee)
                        .textInputAutocapitalization(.words)
                }

                Section("Category") {
                    CategoryGrid(categories: categories, selection: $category)
                        .padding(.vertical, 4)
                }

                Section {
                    TextField("Note (optional)", text: $note)
                    TripPicker(trips: trips, selection: $trip)
                    Toggle("Remember payee & category for next time", isOn: $remember)
                }

                if let raw = expense.rawMessage {
                    Section {
                        DisclosureGroup("Original SMS", isExpanded: $showRaw) {
                            Text(raw).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }

                Section {
                    Button("Not a payment – delete", role: .destructive) {
                        context.delete(expense)
                        try? context.save()
                        dismiss()
                    }
                }
            }
            .navigationTitle("What was this for?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .bold()
                        .disabled(category == nil)
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.large])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        payee = expense.payee
        note = expense.note
        trip = expense.trip
        category = expense.categoryName
        // Suggest the category you used last time for this person/UPI ID.
        if category == nil, let rule = ExpenseService.rule(for: expense, context: context) {
            category = rule.categoryName
            if payee.isEmpty { payee = rule.payeeName }
        }
    }

    private func save() {
        expense.payee = payee.trimmingCharacters(in: .whitespaces)
        expense.note = note
        expense.categoryName = category
        expense.trip = trip
        if remember { ExpenseService.remember(expense, context: context) }
        try? context.save()
        dismiss()
    }
}
