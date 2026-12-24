import SwiftUI
import SwiftData
import Charts

// MARK: - Data helpers

struct CategoryTotal: Identifiable {
    let name: String
    let amount: Double
    /// Symbol to show instead of a category's own icon (used for payees).
    var icon: String? = nil
    /// Number of payments (shown for payees).
    var count: Int = 0
    var id: String { name }

    /// Spending by category (your share only).
    /// broad = true groups sub-categories under Food, Shopping…; false keeps Restaurants, Groceries… separate.
    static func make(from expenses: [Expense], categories: [SpendCategory], broad: Bool = true) -> [CategoryTotal] {
        Dictionary(grouping: expenses.filter { $0.kind == .expense }) { e in
            broad ? categories.broadName(for: e.categoryName) : (e.categoryName ?? "Uncategorised")
        }
            .map { CategoryTotal(name: $0.key, amount: $0.value.reduce(0) { $0 + $1.spend }) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }

    /// Spending by payee (your share only): the top 8, then everyone else as "Others".
    /// Each payee gets the icon of the category you use most for them.
    static func makePayees(from expenses: [Expense], categories: [SpendCategory]) -> [CategoryTotal] {
        let byPayee = Dictionary(grouping: expenses.filter { $0.kind == .expense }) { $0.displayPayee }
        let all = byPayee.map { name, items -> CategoryTotal in
            let usual = Dictionary(grouping: items) { $0.categoryName ?? "" }
                .max { $0.value.count < $1.value.count }?.key
            let icon = categories.named(usual)?.icon ?? "person"
            return CategoryTotal(name: name, amount: items.reduce(0) { $0 + $1.spend }, icon: icon, count: items.count)
        }
        .filter { $0.amount > 0 }
        .sorted { $0.amount > $1.amount }

        guard all.count > 9 else { return all }
        let rest = all.dropFirst(8)
        let others = CategoryTotal(name: "Others (\(rest.count))", amount: rest.reduce(0) { $0 + $1.amount },
                                   icon: "ellipsis", count: rest.reduce(0) { $0 + $1.count })
        return Array(all.prefix(8)) + [others]
    }

    /// Income by category (split repayments left out).
    static func makeIncome(from transactions: [Expense]) -> [CategoryTotal] {
        Dictionary(grouping: transactions.filter { $0.income > 0 }) { $0.categoryName ?? "Uncategorised" }
            .map { CategoryTotal(name: $0.key, amount: $0.value.reduce(0) { $0 + $1.income }) }
            .sorted { $0.amount > $1.amount }
    }
}

// MARK: - Card style (standard iOS grouped card)

extension View {
    func card(cornerRadius: CGFloat = 16) -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct CardTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .kerning(0.6)
            .foregroundStyle(Theme.secondaryText)
    }
}

/// Thin track with a coloured fill showing a share of the total.
struct ShareBar: View {
    let fraction: Double
    var shade: Color = Theme.accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(shade).frame(width: max(3, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Shared chart pieces (also used on trip pages)

/// Same look as the bar chart: the biggest slice in blue, the others in greys.
enum SliceColor {
    private static let greys: [Color] = [Color(.systemGray), Color(.systemGray2), Color(.systemGray3)]

    static func shade(_ rank: Int) -> Color {
        rank == 0 ? Theme.accent : greys[(rank - 1) % greys.count]
    }
}

struct CategoryDonut: View {
    let totals: [CategoryTotal]
    let categories: [SpendCategory]

    var body: some View {
        Chart(Array(totals.enumerated()), id: \.element.id) { pair in
            SectorMark(angle: .value("Amount", pair.element.amount), innerRadius: .ratio(0.62), angularInset: 2)
                .foregroundStyle(SliceColor.shade(pair.offset))
                .cornerRadius(4)
        }
    }
}

struct CategoryTotalRow: View {
    let item: CategoryTotal
    let categories: [SpendCategory]
    let grandTotal: Double
    var rank: Int = 0
    var count: Int = 1

    private var fraction: Double { grandTotal > 0 ? item.amount / grandTotal : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if let icon = item.icon {
                    Image(systemName: icon)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                        .frame(width: 30, height: 30)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    CategoryIcon(category: categories.named(item.name), size: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1)
                    if item.count > 0 {
                        Text("\(item.count) payment\(item.count == 1 ? "" : "s")")
                            .font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                Text(item.amount.inr).monospacedDigit()
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 36, alignment: .trailing)
            }
            ShareBar(fraction: fraction, shade: SliceColor.shade(rank))
                .padding(.leading, 40)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Insights tab

struct InsightsView: View {
    @Query(sort: \Expense.date) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query(filter: #Predicate<SplitShare> { $0.isSettled }) private var settledShares: [SplitShare]

    @State private var period: Period = .month
    @State private var offset = 0
    @State private var includeTrips = true
    private enum Grouping: String, CaseIterable, Identifiable {
        case broad = "Broad", detailed = "Detailed", payees = "Payees"
        var id: String { rawValue }
    }
    @State private var grouping: Grouping = .broad

    private struct Bucket: Identifiable { let date: Date; let amount: Double; var id: Date { date } }

    private var filtered: [Expense] {
        expenses.filter { e in
            if !includeTrips && e.trip != nil { return false }
            guard let iv = period.interval(offset: offset) else { return true }
            return iv.holds(e.date)
        }
    }

    private var spending: [Expense] { filtered.filter { $0.kind == .expense } }
    private var total: Double { filtered.reduce(0) { $0 + $1.spend } }
    private var received: Double { filtered.reduce(0) { $0 + $1.income } }

    /// Daily bars for week/month, monthly bars for year/all.
    private var bucketUnit: Calendar.Component { (period == .week || period == .month) ? .day : .month }

    /// The day (or month) a date belongs to on the chart.
    private func bucketKey(for date: Date) -> Date {
        let cal = Calendar.current
        return bucketUnit == .day ? cal.startOfDay(for: date)
                                  : (cal.dateInterval(of: .month, for: date)?.start ?? date)
    }

    /// One bar per day (week/month) or month (year), including empty ones, up to today.
    private var buckets: [Bucket] {
        let cal = Calendar.current
        var sums: [Date: Double] = [:]
        for e in spending { sums[bucketKey(for: e.date), default: 0] += e.spend }
        guard let iv = period.interval(offset: offset) else {
            // All time: months that have spending.
            return sums.map { Bucket(date: $0.key, amount: $0.value) }.sorted { $0.date < $1.date }
        }
        var result: [Bucket] = []
        var cursor = iv.start
        let end = min(iv.end, Date.now)
        while cursor < end {
            result.append(Bucket(date: cursor, amount: sums[cursor] ?? 0))
            guard let next = cal.date(byAdding: bucketUnit, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    /// Today's bar (or this month's, in the year view) — the blue one.
    private var currentKey: Date { bucketKey(for: .now) }
    private var currentBucket: Bucket? { buckets.first { $0.date == currentKey } }

    private var average: Double {
        buckets.isEmpty ? 0 : buckets.reduce(0) { $0 + $1.amount } / Double(buckets.count)
    }

    private var averageLabel: String { bucketUnit == .day ? "Daily average" : "Monthly average" }
    private var currentLabel: String { bucketUnit == .day ? "Today" : "This month" }

    private var axisStride: (unit: Calendar.Component, count: Int) {
        switch period {
        case .week: return (.day, 1)
        case .month: return (.day, 7)
        case .year: return (.month, 1)
        case .all: return (.month, 3)
        }
    }

    private var axisFormat: Date.FormatStyle {
        switch period {
        case .week: return .dateTime.weekday(.narrow)
        case .month: return .dateTime.day()
        case .year, .all: return .dateTime.month(.narrow)
        }
    }


    // MARK: Monthly savings (received − spent), last 6 months

    private struct MonthSaving: Identifiable {
        let month: Date
        let received: Double
        let spent: Double
        var saved: Double { received - spent }
        var id: Date { month }
    }

    private var monthlySavings: [MonthSaving] {
        let cal = Calendar.current
        guard let thisMonth = cal.dateInterval(of: .month, for: .now)?.start,
              let firstDate = expenses.first?.date else { return [] }
        let pool = expenses.filter { includeTrips || $0.trip == nil }
        return (0..<6).reversed().compactMap { back -> MonthSaving? in
            guard let start = cal.date(byAdding: .month, value: -back, to: thisMonth),
                  let iv = cal.dateInterval(of: .month, for: start),
                  iv.end > firstDate else { return nil }   // skip months before you started using the app
            let items = pool.filter { iv.holds($0.date) }
            return MonthSaving(month: iv.start,
                               received: items.reduce(0) { $0 + $1.income },
                               spent: items.reduce(0) { $0 + $1.spend })
        }
    }

    private func signed(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + abs(value).inr
    }

    private var savingsCard: some View {
        let months = monthlySavings
        let current = months.last
        let average = months.isEmpty ? 0 : months.reduce(0) { $0 + $1.saved } / Double(months.count)
        let currentMonthStart = Calendar.current.dateInterval(of: .month, for: .now)?.start
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Monthly savings")

            HStack(alignment: .firstTextBaseline, spacing: 28) {
                if let current {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("This month").font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                        Text(signed(current.saved)).font(.title3.bold()).monospacedDigit().foregroundStyle(Theme.accent)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Average").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Text(signed(average)).font(.title3.bold()).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if let current, current.received > 0 {
                let rate = Int((current.saved / current.received * 100).rounded())
                Text(rate >= 0 ? "You've kept \(rate)% of what you received this month."
                               : "You've spent more than you received this month.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }

            Chart {
                ForEach(months) { m in
                    BarMark(x: .value("Month", m.month, unit: .month), y: .value("Saved", m.saved))
                        .foregroundStyle(m.month == currentMonthStart ? Theme.accent : Color(.systemGray2))
                        .cornerRadius(4)
                }
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Color(.separator))
                if months.count > 1 {
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(Color(.systemGray))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Average").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing) { _ in
                    AxisValueLabel().foregroundStyle(Theme.secondaryText)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 150)

            Divider()
            ForEach(Array(months.reversed())) { m in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.month.formatted(.dateTime.month(.wide).year()))
                        Text("In \(m.received.inr) · Out \(m.spent.inr)")
                            .font(.caption2).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Text(signed(m.saved)).monospacedDigit()
                        .foregroundStyle(m.saved >= 0 ? Color.primary : Theme.warning)
                }
            }
        }
        .card()
    }


    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    periodCard
                    totalCard
                    if received > 0 { moneyInOutCard }
                    if !monthlySavings.isEmpty { savingsCard }
                    if !filtered.isEmpty { pocketsCard }
                    if spending.isEmpty {
                        ContentUnavailableView("Nothing spent in this period", systemImage: "chart.pie")
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.top, 20)
                    } else {
                        categoryCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .background(Color(.systemGroupedBackground))
            .pageHeader("Insights")
        }
    }

    // MARK: Cards

    private var periodCard: some View {
        VStack(spacing: 12) {
            PeriodNavigator(period: $period, offset: $offset)
            Toggle("Include trip spending", isOn: $includeTrips)
                .font(.subheadline)
        }
        .card()
    }

    private var totalCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(text: "Spent")
            Text(total.inr)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text("\(spending.count) payments · your share of splits only")
                .font(.caption).foregroundStyle(Theme.secondaryText)
            if !buckets.isEmpty {
                // Battery-style: average in grey, today in blue.
                HStack(alignment: .firstTextBaseline, spacing: 28) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(averageLabel).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Text(average.inr).font(.title3.bold()).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if let current = currentBucket {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(currentLabel).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                            Text(current.amount.inr).font(.title3.bold()).monospacedDigit().foregroundStyle(Theme.accent)
                        }
                    }
                }
                .padding(.top, 12)

                Chart {
                    ForEach(buckets) { b in
                        BarMark(x: .value("Date", b.date, unit: bucketUnit), y: .value("Spent", b.amount))
                            .foregroundStyle(b.date == currentKey ? Theme.accent : Color(.systemGray2))
                            .cornerRadius(4)
                    }
                    if average > 0 {
                        RuleMark(y: .value("Average", average))
                            .foregroundStyle(Color(.systemGray))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, alignment: .trailing) {
                                Text("Average").font(.caption2).foregroundStyle(.secondary)
                            }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisValueLabel().foregroundStyle(Theme.secondaryText)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: axisStride.unit, count: axisStride.count)) { _ in
                        AxisValueLabel(format: axisFormat, centered: true)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .frame(height: 170)
                .padding(.top, 10)
            }
        }
        .card()
    }

    private var moneyInOutCard: some View {
        let incomeTotals = CategoryTotal.makeIncome(from: filtered)
        let net = received - total
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Money in vs out")
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Received").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text(received.inr).font(.title3.bold()).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spent").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text(total.inr).font(.title3.bold()).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Net").font(.caption).foregroundStyle(Theme.secondaryText)
                    Text((net >= 0 ? "+" : "−") + abs(net).inr).font(.title3.bold()).monospacedDigit()
                        .foregroundStyle(net >= 0 ? Theme.moneyIn : Theme.warning)
                }
            }
            if !incomeTotals.isEmpty {
                Divider()
                ForEach(Array(incomeTotals.enumerated()), id: \.element.id) { pair in
                    CategoryTotalRow(item: pair.element, categories: categories, grandTotal: received,
                                     rank: pair.offset, count: incomeTotals.count)
                }
            }
        }
        .card()
    }

    private var categoryCard: some View {
        let totals: [CategoryTotal] = switch grouping {
        case .broad: CategoryTotal.make(from: spending, categories: categories, broad: true)
        case .detailed: CategoryTotal.make(from: spending, categories: categories, broad: false)
        case .payees: CategoryTotal.makePayees(from: spending, categories: categories)
        }
        return VStack(alignment: .leading, spacing: 14) {
            CardTitle(text: grouping == .payees ? "By payee" : "By category")
            Picker("Group by", selection: $grouping) {
                ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            ZStack {
                CategoryDonut(totals: totals, categories: categories)
                VStack(spacing: 2) {
                    Text(total.inr).font(.headline).monospacedDigit()
                    Text(grouping == .payees ? "\(spending.count) payments" : "\(totals.count) categories")
                        .font(.caption2).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 210)
            ForEach(Array(totals.enumerated()), id: \.element.id) { pair in
                CategoryTotalRow(item: pair.element, categories: categories, grandTotal: total,
                                 rank: pair.offset, count: totals.count)
            }
        }
        .card()
    }

    /// Cash vs UPI/bank for the selected period: what came in, what went out, and the change.
    private var pocketsCard: some View {
        let iv = period.interval(offset: offset)
        let repayments = settledShares.filter { share in
            guard let date = share.settledAt else { return false }
            return iv?.holds(date) ?? true
        }
        let flow = MoneyFlow.compute(filtered, manualRepayments: repayments)
        return VStack(alignment: .leading, spacing: 14) {
            CardTitle(text: "Cash vs UPI")
            HStack(alignment: .top, spacing: 0) {
                pocketColumn("Cash", icon: "banknote", moneyIn: flow.cashIn, moneyOut: flow.cashOut, net: flow.cashNet)
                Divider().padding(.horizontal, 14)
                pocketColumn("UPI & bank", icon: "building.columns", moneyIn: flow.bankIn, moneyOut: flow.bankOut, net: flow.bankNet)
            }
            Text(pocketHint(flow))
                .font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .card()
    }

    private func pocketColumn(_ title: String, icon: String, moneyIn: Double, moneyOut: Double, net: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            Text(signed(net))
                .font(.title3.bold()).monospacedDigit()
                .foregroundStyle(net >= 0 ? Theme.moneyIn : Theme.warning)
            HStack { Text("In").foregroundStyle(.secondary); Spacer(); Text(moneyIn.inr).monospacedDigit() }
                .font(.caption)
            HStack { Text("Out").foregroundStyle(.secondary); Spacer(); Text(moneyOut.inr).monospacedDigit() }
                .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One plain-English line about where the money is building up or running down.
    private func pocketHint(_ f: MoneyFlow) -> String {
        if f.cashNet < 0 && f.bankNet > 0 {
            return "You're spending more cash than you get, while UPI is building up. An ATM withdrawal or a cash-for-UPI swap with a friend would balance it."
        }
        if f.cashNet > 0 && f.bankNet < 0 {
            return "Cash is piling up while UPI runs down. Depositing cash, or giving a friend cash for UPI, would balance it."
        }
        return "Counts full bills you paid and all money that came back (repayments too), so it shows where your money actually went. Log ATM withdrawals as Cash ↔ UPI from the + button."
    }
}
