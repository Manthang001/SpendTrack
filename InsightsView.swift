import SwiftUI
import SwiftData
import Charts

// MARK: - Data helpers

struct CategoryTotal: Identifiable {
    let name: String
    let amount: Double
    var id: String { name }

    /// Spending by category (your share only).
    /// broad = true groups sub-categories under Food, Shopping…; false keeps Restaurants, Groceries… separate.
    static func make(from expenses: [Expense], categories: [SpendCategory], broad: Bool = true) -> [CategoryTotal] {
        Dictionary(grouping: expenses.filter { !$0.isIncome }) { e in
            broad ? categories.broadName(for: e.categoryName) : (e.categoryName ?? "Uncategorised")
        }
            .map { CategoryTotal(name: $0.key, amount: $0.value.reduce(0) { $0 + $1.spend }) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }

    /// Income by category (split repayments left out).
    static func makeIncome(from transactions: [Expense]) -> [CategoryTotal] {
        Dictionary(grouping: transactions.filter { $0.income > 0 }) { $0.categoryName ?? "Uncategorised" }
            .map { CategoryTotal(name: $0.key, amount: $0.value.reduce(0) { $0 + $1.income }) }
            .sorted { $0.amount > $1.amount }
    }
}

// MARK: - Monochrome look

enum Mono {
    /// White for the biggest slice, fading to dark grey for the smallest.
    static func shade(_ rank: Int, of count: Int) -> Color {
        guard count > 1 else { return .white }
        let t = Double(rank) / Double(count - 1)
        return Color(white: 1.0 - 0.7 * t)
    }
}

extension View {
    /// Apple "Liquid Glass" card on iOS 26+, frosted material on older iOS.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let padded = self
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        if #available(iOS 26.0, *) {
            padded
                .background(Color.white.opacity(0.04), in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            padded
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        }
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

/// Thin grey track with a white fill, used instead of coloured bars.
struct ShareBar: View {
    let fraction: Double
    var shade: Color = .white

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(shade).frame(width: max(3, geo.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Shared chart pieces (also used on trip pages)

struct CategoryDonut: View {
    let totals: [CategoryTotal]
    let categories: [SpendCategory]

    var body: some View {
        Chart(Array(totals.enumerated()), id: \.element.id) { pair in
            SectorMark(angle: .value("Amount", pair.element.amount), innerRadius: .ratio(0.62), angularInset: 2)
                .foregroundStyle(Mono.shade(pair.offset, of: totals.count))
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
                CategoryIcon(category: categories.named(item.name), size: 30)
                Text(item.name)
                Spacer()
                Text(item.amount.inr).monospacedDigit()
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 36, alignment: .trailing)
            }
            ShareBar(fraction: fraction, shade: Mono.shade(rank, of: count))
                .padding(.leading, 40)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Insights tab

struct InsightsView: View {
    @Query(sort: \Expense.date) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]

    @State private var period: Period = .month
    @State private var offset = 0
    @State private var includeTrips = true
    @State private var broadView = true

    private struct Bucket: Identifiable { let date: Date; let amount: Double; var id: Date { date } }
    private struct PayeeTotal: Identifiable { let name: String; let amount: Double; let count: Int; var id: String { name } }
    private struct MethodTotal: Identifiable { let method: PaymentMethod; let amount: Double; var id: String { method.rawValue } }

    private var filtered: [Expense] {
        expenses.filter { e in
            if !includeTrips && e.trip != nil { return false }
            guard let iv = period.interval(offset: offset) else { return true }
            return iv.holds(e.date)
        }
    }

    private var spending: [Expense] { filtered.filter { !$0.isIncome } }
    private var total: Double { filtered.reduce(0) { $0 + $1.spend } }
    private var received: Double { filtered.reduce(0) { $0 + $1.income } }

    /// Daily bars for week/month, monthly bars for year/all.
    private var bucketUnit: Calendar.Component { (period == .week || period == .month) ? .day : .month }

    private var buckets: [Bucket] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: spending) { e -> Date in
            bucketUnit == .day ? cal.startOfDay(for: e.date)
                               : cal.dateInterval(of: .month, for: e.date)?.start ?? e.date
        }
        return grouped.map { Bucket(date: $0.key, amount: $0.value.reduce(0) { $0 + $1.spend }) }
            .sorted { $0.date < $1.date }
    }

    private var topPayees: [PayeeTotal] {
        let all = Dictionary(grouping: spending) { $0.displayPayee }
            .map { PayeeTotal(name: $0.key, amount: $0.value.reduce(0) { $0 + $1.spend }, count: $0.value.count) }
            .sorted { $0.amount > $1.amount }
        return Array(all.prefix(5))
    }

    private var methodSplit: [MethodTotal] {
        PaymentMethod.allCases
            .map { m in MethodTotal(method: m, amount: spending.filter { $0.method == m }.reduce(0) { $0 + $1.spend }) }
            .filter { $0.amount > 0 }
            .sorted { $0.amount > $1.amount }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    periodCard
                    totalCard
                    if received > 0 { moneyInOutCard }
                    if spending.isEmpty {
                        ContentUnavailableView("Nothing spent in this period", systemImage: "chart.pie")
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.top, 20)
                    } else {
                        categoryCard
                        payeesCard
                        methodCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .background(Color.black)
            .navigationTitle("Insights")
        }
    }

    // MARK: Cards

    private var periodCard: some View {
        VStack(spacing: 12) {
            PeriodNavigator(period: $period, offset: $offset)
            Toggle("Include trip spending", isOn: $includeTrips)
                    .tint(Theme.pop)
                .font(.subheadline)
        }
        .glassCard()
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
                Chart(buckets) { b in
                    BarMark(x: .value("Date", b.date, unit: bucketUnit), y: .value("Spent", b.amount))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .cornerRadius(3)
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel().foregroundStyle(Theme.secondaryText)
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().foregroundStyle(Theme.secondaryText)
                    }
                }
                .frame(height: 170)
                .padding(.top, 10)
            }
        }
        .glassCard()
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
                }
            }
            if !incomeTotals.isEmpty {
                Divider().overlay(Color.white.opacity(0.1))
                ForEach(Array(incomeTotals.enumerated()), id: \.element.id) { pair in
                    CategoryTotalRow(item: pair.element, categories: categories, grandTotal: received,
                                     rank: pair.offset, count: incomeTotals.count)
                }
            }
        }
        .glassCard()
    }

    private var categoryCard: some View {
        let totals = CategoryTotal.make(from: spending, categories: categories, broad: broadView)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                CardTitle(text: "By category")
                Spacer()
                Picker("Group by", selection: $broadView) {
                    Text("Broad").tag(true)
                    Text("Detailed").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }
            ZStack {
                CategoryDonut(totals: totals, categories: categories)
                VStack(spacing: 2) {
                    Text(total.inr).font(.headline).monospacedDigit()
                    Text("\(totals.count) categories").font(.caption2).foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 210)
            ForEach(Array(totals.enumerated()), id: \.element.id) { pair in
                CategoryTotalRow(item: pair.element, categories: categories, grandTotal: total,
                                 rank: pair.offset, count: totals.count)
            }
        }
        .glassCard()
    }

    private var payeesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Top payees")
            ForEach(topPayees) { p in
                HStack {
                    Text(p.name).lineLimit(1)
                    Text("×\(p.count)").font(.caption).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Text(p.amount.inr).monospacedDigit()
                }
            }
        }
        .glassCard()
    }

    private var methodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "UPI vs cash")
            ForEach(methodSplit) { m in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(m.method.rawValue, systemImage: m.method.icon)
                        Spacer()
                        Text(m.amount.inr).monospacedDigit()
                    }
                    ShareBar(fraction: total > 0 ? m.amount / total : 0)
                }
            }
        }
        .glassCard()
    }
}
