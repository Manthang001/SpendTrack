import SwiftUI
import SwiftData

// MARK: - Filters shared by History and its detail pages

struct HistoryFilter: Hashable {
    var search = ""
    var category: String?
    var method: PaymentMethod?
    var kind: TxKind?

    var isActive: Bool { category != nil || method != nil || kind != nil }

    func matches(_ e: Expense, categories: [SpendCategory]) -> Bool {
        if let category, categories.broadName(for: e.categoryName) != category { return false }
        if let method, e.method != method { return false }
        if let kind, e.kind != kind { return false }
        let q = search.lowercased()
        if !q.isEmpty {
            let people = e.splits.map(\.personName).joined(separator: " ")
            let hay = "\(e.payee) \(e.payeeVPA ?? "") \(e.note) \(e.categoryName ?? "") \(e.trip?.name ?? "") \(people)".lowercased()
            if !hay.contains(q) { return false }
        }
        return true
    }
}

extension DateInterval {
    /// Start included, end excluded (so midnight belongs to the next day/week/month only).
    func holds(_ date: Date) -> Bool { date >= start && date < end }
}

// MARK: - Splitting a period into weeks or months

enum Slicer {
    /// Weeks inside a month (first and last week cut to the month), newest first, none in the future.
    static func weeks(in range: DateInterval) -> [DateInterval] {
        slices(in: range, by: .weekOfYear)
    }

    /// Months inside a year, newest first, none in the future.
    static func months(in range: DateInterval) -> [DateInterval] {
        slices(in: range, by: .month)
    }

    private static func slices(in range: DateInterval, by unit: Calendar.Component) -> [DateInterval] {
        let cal = Calendar.current
        var result: [DateInterval] = []
        var cursor = range.start
        while cursor < range.end && cursor <= .now {
            guard let piece = cal.dateInterval(of: unit, for: cursor) else { break }
            let start = max(piece.start, range.start)
            let end = min(piece.end, range.end)
            if end > start { result.append(DateInterval(start: start, end: end)) }
            cursor = piece.end
        }
        return result.reversed()
    }

    static func weekTitle(_ iv: DateInterval) -> String {
        let last = iv.end.addingTimeInterval(-1)
        let f = Date.FormatStyle().day().month(.abbreviated)
        return "\(iv.start.formatted(f)) – \(last.formatted(f))"
    }

    static func monthTitle(_ iv: DateInterval) -> String {
        iv.start.formatted(.dateTime.month(.wide).year())
    }
}

// MARK: - Reusable pieces

/// One row for a week or month: name, number of payments, totals, and an arrow.
struct SliceRow: View {
    let title: String
    let items: [Expense]

    var body: some View {
        let spent = items.reduce(0) { $0 + $1.spend }
        let received = items.reduce(0) { $0 + $1.income }
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(items.isEmpty ? Theme.secondaryText : Color.primary)
                Text(items.isEmpty ? "No payments" : "\(items.count) transaction\(items.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(spent.inr).monospacedDigit()
                    .foregroundStyle(items.isEmpty ? Theme.secondaryText : Color.primary)
                if received > 0 {
                    Text("+" + received.inr).font(.caption.monospacedDigit()).foregroundStyle(Theme.moneyIn)
                }
            }
        }
    }
}

/// Totals at the top of a History page.
struct TotalsRows: View {
    let items: [Expense]

    var body: some View {
        HStack {
            Text("Spent").foregroundStyle(Theme.secondaryText)
            Spacer()
            Text(items.reduce(0) { $0 + $1.spend }.inr)
                .font(.title3.bold().monospacedDigit())
        }
        let received = items.reduce(0) { $0 + $1.income }
        if received > 0 {
            HStack {
                Text("Received").foregroundStyle(Theme.secondaryText)
                Spacer()
                Text("+" + received.inr).monospacedDigit().foregroundStyle(Theme.moneyIn)
            }
        }
    }
}

/// Transactions grouped into one section per day.
struct DaySections: View {
    let items: [Expense]
    let categories: [SpendCategory]
    let onTap: (Expense) -> Void
    let onDelete: (Expense) -> Void

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [Expense]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.date) }
            .map { DayGroup(day: $0.key, items: $0.value.sorted { a, b in a.date > b.date }) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        ForEach(groups) { group in
            Section {
                ForEach(group.items) { e in
                    Button { onTap(e) } label: { ExpenseRow(expense: e, categories: categories) }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Delete", role: .destructive) { onDelete(e) }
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
    }
}

// MARK: - History tab

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]

    @State private var period: Period = .week
    @State private var offset = 0
    @State private var filter = HistoryFilter()
    @State private var editing: Expense?

    private var filtered: [Expense] {
        let iv = period.interval(offset: offset)
        return expenses.filter { e in
            if let iv, !iv.holds(e.date) { return false }
            return filter.matches(e, categories: categories)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PeriodNavigator(period: $period, offset: $offset)
                    TotalsRows(items: filtered)
                }

                if let iv = period.interval(offset: offset), period == .month {
                    Section("Weeks") {
                        ForEach(Slicer.weeks(in: iv), id: \.start) { week in
                            NavigationLink {
                                HistoryDetailView(interval: week, title: Slicer.weekTitle(week),
                                                  filter: filter, showWeeks: false)
                            } label: {
                                SliceRow(title: Slicer.weekTitle(week), items: filtered.filter { week.holds($0.date) })
                            }
                        }
                    }
                } else if let iv = period.interval(offset: offset), period == .year {
                    Section("Months") {
                        ForEach(Slicer.months(in: iv), id: \.start) { month in
                            NavigationLink {
                                HistoryDetailView(interval: month, title: Slicer.monthTitle(month),
                                                  filter: filter, showWeeks: true)
                            } label: {
                                SliceRow(title: Slicer.monthTitle(month), items: filtered.filter { month.holds($0.date) })
                            }
                        }
                    }
                } else {
                    DaySections(items: filtered, categories: categories,
                                onTap: { editing = $0 },
                                onDelete: { ExpenseService.delete($0, context: context) })
                    if filtered.isEmpty {
                        ContentUnavailableView("No payments", systemImage: "tray")
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .pageHeader("History") {
                Menu {
                    Picker("Category", selection: $filter.category) {
                        Text("All categories").tag(String?.none)
                        ForEach(categories.broad) { Text($0.name).tag(Optional($0.name)) }
                    }
                    Picker("Type", selection: $filter.kind) {
                        Text("Spent & received").tag(TxKind?.none)
                        ForEach(TxKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    Picker("Method", selection: $filter.method) {
                        Text("All methods").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    if filter.isActive {
                        Divider()
                        Button("Clear filters") {
                            filter.category = nil
                            filter.kind = nil
                            filter.method = nil
                        }
                    }
                } label: {
                    HeaderIcon(systemImage: filter.isActive
                               ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                }
                .accessibilityLabel("Filter")
            } below: {
                HeaderSearchField(text: $filter.search, prompt: "Payee, UPI ID, note, trip, friend")
            }
            .sheet(item: $editing) { ExpenseEditor(expense: $0) }
        }
    }
}

// MARK: - Detail page for one month (split into weeks) or one week (split into days)

struct HistoryDetailView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]

    let interval: DateInterval
    let title: String
    let filter: HistoryFilter
    /// true for a month opened from the year view: show its weeks. false: show days.
    let showWeeks: Bool

    @State private var editing: Expense?

    private var items: [Expense] {
        expenses.filter { interval.holds($0.date) && filter.matches($0, categories: categories) }
    }

    var body: some View {
        List {
            Section {
                TotalsRows(items: items)
            }
            if showWeeks {
                Section("Weeks") {
                    ForEach(Slicer.weeks(in: interval), id: \.start) { week in
                        NavigationLink {
                            HistoryDetailView(interval: week, title: Slicer.weekTitle(week),
                                              filter: filter, showWeeks: false)
                        } label: {
                            SliceRow(title: Slicer.weekTitle(week), items: items.filter { week.holds($0.date) })
                        }
                    }
                }
            } else {
                DaySections(items: items, categories: categories,
                            onTap: { editing = $0 },
                            onDelete: { ExpenseService.delete($0, context: context) })
                if items.isEmpty {
                    ContentUnavailableView("No payments", systemImage: "tray")
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { ExpenseEditor(expense: $0) }
    }
}
