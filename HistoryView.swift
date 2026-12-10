import SwiftUI
import SwiftData

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]

    @State private var period: Period = .week
    @State private var offset = 0
    @State private var search = ""
    @State private var categoryFilter: String?
    @State private var methodFilter: PaymentMethod?
    @State private var kindFilter: TxKind?
    @State private var editing: Expense?

    private var filtered: [Expense] {
        let iv = period.interval(offset: offset)
        let q = search.lowercased()
        return expenses.filter { e in
            if let iv, !iv.contains(e.date) { return false }
            if let c = categoryFilter, categories.broadName(for: e.categoryName) != c { return false }
            if let m = methodFilter, e.method != m { return false }
            if let k = kindFilter, e.kind != k { return false }
            if !q.isEmpty {
                let people = e.splits.map(\.personName).joined(separator: " ")
                let hay = "\(e.payee) \(e.payeeVPA ?? "") \(e.note) \(e.categoryName ?? "") \(e.trip?.name ?? "") \(people)".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [Expense]
        var id: Date { day }
    }

    private var byDay: [DayGroup] {
        Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
            .map { DayGroup(day: $0.key, items: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PeriodNavigator(period: $period, offset: $offset)
                    HStack {
                        Text("Spent").foregroundStyle(.secondary)
                        Spacer()
                        Text(filtered.reduce(0) { $0 + $1.spend }.inr)
                            .font(.title3.bold().monospacedDigit())
                    }
                    let received = filtered.reduce(0) { $0 + $1.income }
                    if received > 0 {
                        HStack {
                            Text("Received").foregroundStyle(.secondary)
                            Spacer()
                            Text("+" + received.inr).monospacedDigit().foregroundStyle(Theme.moneyIn)
                        }
                    }
                }

                ForEach(byDay) { group in
                    Section {
                        ForEach(group.items) { e in
                            Button { editing = e } label: { ExpenseRow(expense: e, categories: categories) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("Delete", role: .destructive) {
                                        ExpenseService.delete(e, context: context)
                                    }
                                }
                        }
                    } header: {
                        HStack {
                            Text(group.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            Spacer()
                            Text(group.items.reduce(0) { $0 + $1.spend }.inr)
                        }
                    }
                }

                if filtered.isEmpty {
                    ContentUnavailableView("No payments", systemImage: "tray")
                }
            }
            .searchable(text: $search, prompt: "Payee, UPI ID, note, trip")
            .navigationTitle("History")
            .toolbar {
                Menu {
                    Picker("Category", selection: $categoryFilter) {
                        Text("All categories").tag(String?.none)
                        ForEach(categories.broad) { Text($0.name).tag(Optional($0.name)) }
                    }
                    Picker("Type", selection: $kindFilter) {
                        Text("Spent & received").tag(TxKind?.none)
                        ForEach(TxKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    Picker("Method", selection: $methodFilter) {
                        Text("All methods").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                } label: {
                    Image(systemName: (categoryFilter != nil || methodFilter != nil || kindFilter != nil)
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
            }
            .sheet(item: $editing) { ExpenseEditor(expense: $0) }
        }
    }
}
