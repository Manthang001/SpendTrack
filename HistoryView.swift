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
    @State private var editing: Expense?

    private var filtered: [Expense] {
        let iv = period.interval(offset: offset)
        let q = search.lowercased()
        return expenses.filter { e in
            if let iv, !iv.contains(e.date) { return false }
            if let c = categoryFilter, categories.broadName(for: e.categoryName) != c { return false }
            if let m = methodFilter, e.method != m { return false }
            if !q.isEmpty {
                let hay = "\(e.payee) \(e.payeeVPA ?? "") \(e.note) \(e.categoryName ?? "") \(e.trip?.name ?? "")".lowercased()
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
                        Text("Total").foregroundStyle(.secondary)
                        Spacer()
                        Text(filtered.reduce(0) { $0 + $1.amount }.inr)
                            .font(.title3.bold().monospacedDigit())
                    }
                }

                ForEach(byDay) { group in
                    Section {
                        ForEach(group.items) { e in
                            Button { editing = e } label: { ExpenseRow(expense: e, categories: categories) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("Delete", role: .destructive) {
                                        context.delete(e)
                                        try? context.save()
                                    }
                                }
                        }
                    } header: {
                        HStack {
                            Text(group.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            Spacer()
                            Text(group.items.reduce(0) { $0 + $1.amount }.inr)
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
                    Picker("Method", selection: $methodFilter) {
                        Text("All methods").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                } label: {
                    Image(systemName: (categoryFilter != nil || methodFilter != nil)
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
            }
            .sheet(item: $editing) { ExpenseEditor(expense: $0) }
        }
    }
}
