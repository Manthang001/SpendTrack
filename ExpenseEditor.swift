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

    @State private var amount: Double?
    @State private var payee = ""
    @State private var category: String?
    @State private var method: PaymentMethod = .cash
    @State private var date = Date()
    @State private var trip: Trip?
    @State private var note = ""
    @State private var loaded = false
    @State private var tripTouched = false
    @FocusState private var amountFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("₹").font(.title.bold()).foregroundStyle(.secondary)
                        TextField("0", value: $amount, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .focused($amountFocused)
                    }
                    Picker("Paid with", selection: $method) {
                        ForEach(PaymentMethod.allCases) { m in
                            Label(m.rawValue, systemImage: m.icon).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Paid to") {
                    TextField("Shop / person", text: $payee)
                        .textInputAutocapitalization(.words)
                }

                Section("Category") {
                    CategoryGrid(categories: categories, selection: $category)
                        .padding(.vertical, 4)
                }

                Section {
                    DatePicker("When", selection: $date)
                        .onChange(of: date) { autoTrip() }
                    TripPicker(trips: trips, selection: Binding(
                        get: { trip },
                        set: { trip = $0; tripTouched = true }))
                    TextField("Note (optional)", text: $note)
                }

                if let expense {
                    Section {
                        Button("Delete payment", role: .destructive) {
                            context.delete(expense)
                            try? context.save()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(expense == nil ? "New \(method.rawValue) Payment" : "Edit Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .bold()
                        .disabled((amount ?? 0) <= 0 || category == nil)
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
            tripTouched = true
        } else {
            method = defaultMethod
            trip = defaultTrip ?? ExpenseService.trip(for: date, context: context)
            if defaultTrip != nil { tripTouched = true }
            amountFocused = true
        }
    }

    /// If you back-date a cash payment, put it in whichever trip covered that day.
    private func autoTrip() {
        guard !tripTouched else { return }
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
        e.categoryName = category
        e.method = method
        e.date = date
        e.trip = trip
        e.note = note
        try? context.save()
        dismiss()
    }
}
