import SwiftUI
import SwiftData
import Charts

struct CategoryTotal: Identifiable {
    let name: String
    let amount: Double
    var id: String { name }

    /// broad = true groups sub-categories under Food, Shopping…; false keeps Restaurants, Groceries… separate.
    /// Spending by category (your share only).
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

struct CategoryDonut: View {
    let totals: [CategoryTotal]
    let categories: [SpendCategory]

    var body: some View {
        Chart(totals) { item in
            SectorMark(angle: .value("Amount", item.amount), innerRadius: .ratio(0.6), angularInset: 1.5)
                .foregroundStyle(categories.first { $0.name == item.name }?.color ?? .gray)
                .cornerRadius(3)
        }
    }
}

struct CategoryTotalRow: View {
    let item: CategoryTotal
    let categories: [SpendCategory]
    let grandTotal: Double

    var body: some View {
        HStack {
            CategoryIcon(category: categories.first { $0.name == item.name }, size: 28)
            Circle()
                .fill(categories.first { $0.name == item.name }?.color ?? .gray)
                .frame(width: 7, height: 7)
            Text(item.name)
            Spacer()
            VStack(alignment: .trailing) {
                Text(item.amount.inr).monospacedDigit()
                if grandTotal > 0 {
                    Text("\(Int((item.amount / grandTotal * 100).rounded()))%")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct InsightsView: View {
    @Query(sort: \Expense.date) private var expenses: [Expense]
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]

    @State private var period: Period = .month
    @State private var offset = 0
    @State private var includeTrips = true
    @State private var broadView = true

    private var filtered: [Expense] {
        expenses.filter { e in
            if !includeTrips && e.trip != nil { return false }
            guard let iv = period.interval(offset: offset) else { return true }
            return iv.contains(e.date)
        }
    }

    private var spending: [Expense] { filtered.filter { !$0.isIncome } }
    private var total: Double { filtered.reduce(0) { $0 + $1.spend } }
    private var received: Double { filtered.reduce(0) { $0 + $1.income } }

    /// Daily bars for week/month, monthly bars for year/all.
    private var bucketUnit: Calendar.Component { (period == .week || period == .month) ? .day : .month }

    private struct Bucket: Identifiable { let date: Date; let amount: Double; var id: Date { date } }
    private struct PayeeTotal: Identifiable { let name: String; let amount: Double; let count: Int; var id: String { name } }
    private struct MethodTotal: Identifiable { let method: PaymentMethod; let amount: Double; var id: String { method.rawValue } }

    private var buckets: [Bucket] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: spending) { e -> Date in
            bucketUnit == .day ? cal.startOfDay(for: e.date)
                               : cal.dateInterval(of: .month, for: e.date)?.start ?? e.date
        }
        return grouped.map { Bucket(date: $0.key, amount: $0.value.reduce(0) { $0 + $1.spend }) }.sorted { $0.date < $1.date }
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
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PeriodNavigator(period: $period, offset: $offset)
                    Toggle("Include trip spending", isOn: $includeTrips)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Total spent").font(.caption).foregroundStyle(.secondary)
                        Text(total.inr).font(.system(size: 34, weight: .bold, design: .rounded))
                        Text("\(spending.count) payments · your share of splits only").font(.caption).foregroundStyle(.secondary)
                    }
                    if !buckets.isEmpty {
                        Chart(buckets) { b in
                            BarMark(x: .value("Date", b.date, unit: bucketUnit), y: .value("Spent", b.amount))
                                .foregroundStyle(Theme.gradient)
                                .cornerRadius(3)
                        }
                        .frame(height: 160)
                    }
                }

                if received > 0 {
                    let incomeTotals = CategoryTotal.makeIncome(from: filtered)
                    Section("Money in vs out") {
                        HStack {
                            Label("Received", systemImage: "arrow.down.circle").foregroundStyle(Theme.moneyIn)
                            Spacer()
                            Text(received.inr).monospacedDigit()
                        }
                        HStack {
                            Label("Spent", systemImage: "arrow.up.circle")
                            Spacer()
                            Text(total.inr).monospacedDigit()
                        }
                        HStack {
                            Text("Net").bold()
                            Spacer()
                            Text((received >= total ? "+" : "−") + abs(received - total).inr)
                                .bold().monospacedDigit()
                                .foregroundStyle(received >= total ? Theme.moneyIn : Theme.warning)
                        }
                        ForEach(incomeTotals) { CategoryTotalRow(item: $0, categories: categories, grandTotal: received) }
                    }
                }

                if !spending.isEmpty {
                    let totals = CategoryTotal.make(from: spending, categories: categories, broad: broadView)
                    Section("By category") {
                        Picker("Group by", selection: $broadView) {
                            Text("Broad").tag(true)
                            Text("Detailed").tag(false)
                        }
                        .pickerStyle(.segmented)
                        CategoryDonut(totals: totals, categories: categories).frame(height: 200)
                        ForEach(totals) { CategoryTotalRow(item: $0, categories: categories, grandTotal: total) }
                    }

                    Section("Top payees") {
                        ForEach(topPayees) { p in
                            HStack {
                                Text(p.name).lineLimit(1)
                                Text("×\(p.count)").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(p.amount.inr).monospacedDigit()
                            }
                        }
                    }

                    Section("UPI vs cash") {
                        ForEach(methodSplit) { m in
                            HStack {
                                Label(m.method.rawValue, systemImage: m.method.icon)
                                Spacer()
                                Text(m.amount.inr).monospacedDigit()
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("Nothing spent in this period", systemImage: "chart.pie")
                }
            }
            .navigationTitle("Insights")
        }
    }
}
