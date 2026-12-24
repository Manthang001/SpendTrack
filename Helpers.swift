import SwiftUI

extension Double {
    /// ₹1,23,456.5 style (Indian grouping).
    var inr: String {
        formatted(.currency(code: "INR").locale(Locale(identifier: "en_IN")).precision(.fractionLength(0...2)))
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

// MARK: - Week / month / year periods

enum Period: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month", year = "Year", all = "All"
    var id: String { rawValue }

    private var component: Calendar.Component? {
        switch self {
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        case .all: return nil
        }
    }

    /// offset 0 = current week/month/year, -1 = previous, etc.
    func interval(offset: Int, now: Date = .now) -> DateInterval? {
        guard let comp = component else { return nil }
        let cal = Calendar.current
        let ref = cal.date(byAdding: comp, value: offset, to: now) ?? now
        return cal.dateInterval(of: comp, for: ref)
    }

    func title(offset: Int) -> String {
        guard let iv = interval(offset: offset) else { return "All time" }
        switch self {
        case .week:
            if offset == 0 { return "This week" }
            if offset == -1 { return "Last week" }
            let end = iv.end.addingTimeInterval(-1)
            return "\(iv.start.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated)))"
        case .month:
            return offset == 0 ? "This month" : iv.start.formatted(.dateTime.month(.wide).year())
        case .year:
            return iv.start.formatted(.dateTime.year())
        case .all:
            return "All time"
        }
    }
}

struct PeriodNavigator: View {
    @Binding var period: Period
    @Binding var offset: Int

    var body: some View {
        VStack(spacing: 8) {
            Picker("Period", selection: $period) {
                ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: period) { offset = 0 }

            if period != .all {
                HStack {
                    Button { offset -= 1 } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(period.title(offset: offset)).font(.headline)
                    Spacer()
                    Button { offset += 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(offset >= 0)
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

// MARK: - Small shared views

struct CategoryIcon: View {
    let category: SpendCategory?
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: category?.icon ?? "questionmark")
            .font(.system(size: size * 0.42, weight: .regular))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

struct ExpenseRow: View {
    let expense: Expense
    let categories: [SpendCategory]

    private var categoryLabel: String {
        guard let name = expense.categoryName else {
            return expense.isIncome ? "Received · needs a label" : "Needs category"
        }
        if let parent = categories.named(name)?.parentName { return "\(parent) · \(name)" }
        return name
    }

    var body: some View {
        let cat = categories.named(expense.categoryName)
        HStack(spacing: 12) {
            if expense.isTransfer {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else if expense.isSettlement {
                Image(systemName: "arrow.uturn.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                CategoryIcon(category: cat)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.displayPayee).font(.body).lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: expense.method.icon)
                    Text(categoryLabel)
                        .foregroundStyle(expense.isPending ? Color.orange : Theme.secondaryText)
                        .fontWeight(expense.isPending ? .semibold : .regular)
                    if let trip = expense.trip {
                        Text("· \(trip.name)").lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if expense.isTransfer {
                    Text(expense.amount.inr)
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                } else if expense.isIncome {
                    Text("+\(expense.amount.inr)")
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.moneyIn)
                } else {
                    // For split payments, your share is the main number; the full bill goes underneath.
                    Text(expense.myShare.inr)
                        .font(.body.monospacedDigit().weight(.semibold))
                }
                if !expense.splits.isEmpty {
                    Text("of \(expense.amount.inr)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text(expense.date.formatted(.dateTime.hour().minute()))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

extension Array where Element == SpendCategory {
    var broad: [SpendCategory] { filter(\.isBroad) }
    /// Categories for money spent.
    var spending: [SpendCategory] { filter { !$0.isIncome } }
    /// Categories for money received.
    var incomeOnly: [SpendCategory] { filter(\.isIncome) }
    func forKind(_ kind: TxKind) -> [SpendCategory] { kind == .income ? incomeOnly : spending }
    func children(of parent: String) -> [SpendCategory] { filter { $0.parentName == parent } }
    func named(_ name: String?) -> SpendCategory? { first { $0.name == name } }

    /// "Restaurants" → "Food"; "Food" → "Food"; nil → "Uncategorised".
    func broadName(for name: String?) -> String {
        guard let name else { return "Uncategorised" }
        return named(name)?.parentName ?? name
    }
}

/// Pick a broad category (Food, Shopping…) and, optionally, a sub-category (Restaurants, Groceries…).
/// `selection` holds the sub-category name if one is chosen, otherwise the broad name.
struct CategoryGrid: View {
    let categories: [SpendCategory]
    @Binding var selection: String?

    private var selectedBroad: String? {
        guard let selection else { return nil }
        return categories.broadName(for: selection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 10)], spacing: 10) {
                ForEach(categories.broad) { cat in
                    let selected = selectedBroad == cat.name
                    Button {
                        selection = cat.name
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: cat.icon)
                                .font(.system(size: 20))
                                .foregroundStyle(.primary)
                                .frame(height: 30)
                            Text(cat.name)
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 78)
                        .padding(6)
                        .background(selected ? Theme.tileSelected : Theme.tile,
                                    in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .stroke(selected ? Theme.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let broad = selectedBroad, categories.named(broad) != nil {
                let subs = categories.children(of: broad)
                if !subs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("More specific? (optional)").font(.caption).foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(subs) { sub in
                                    let on = selection == sub.name
                                    Button {
                                        selection = on ? broad : sub.name
                                    } label: {
                                        Label(sub.name, systemImage: sub.icon)
                                            .font(.caption)
                                            .padding(.horizontal, 10).padding(.vertical, 7)
                                            .background(on ? Theme.accent : Theme.tile, in: Capsule())
                                            .foregroundStyle(on ? Color.white : Color.primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Picker for "which trip does this belong to?" (or none).
struct TripPicker: View {
    let trips: [Trip]
    @Binding var selection: Trip?

    var body: some View {
        Picker("Trip", selection: $selection) {
            Text("None").tag(Trip?.none)
            ForEach(trips) { trip in
                Text(trip.isActive ? "\(trip.name) (active)" : trip.name).tag(Optional(trip))
            }
        }
    }
}

// MARK: - Page header used by every tab (title and buttons on one line, under the status bar)

/// Round grey button for the header (e.g. Settings gear, filter).
struct HeaderIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 40, height: 40)
            .background(Color(.tertiarySystemFill), in: Circle())
    }
}

private struct PageHeader<Trailing: View, Below: View>: ViewModifier {
    let title: String
    let trailing: Trailing
    let below: Below

    func body(content: Content) -> some View {
        content
            .contentMargins(.top, 4, for: .scrollContent)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 10) {
                    HStack(alignment: .center) {
                        Text(title)
                            .font(.largeTitle.bold())
                        Spacer()
                        trailing
                    }
                    below
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 8)
                .background(Color(.systemGroupedBackground))
            }
    }
}

extension View {
    /// Big title on the left, optional buttons on the right, optional extra row (e.g. search) below.
    func pageHeader<Trailing: View, Below: View>(_ title: String,
                                                 @ViewBuilder trailing: () -> Trailing,
                                                 @ViewBuilder below: () -> Below) -> some View {
        modifier(PageHeader(title: title, trailing: trailing(), below: below()))
    }

    func pageHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        modifier(PageHeader(title: title, trailing: trailing(), below: EmptyView()))
    }

    func pageHeader(_ title: String) -> some View {
        modifier(PageHeader(title: title, trailing: EmptyView(), below: EmptyView()))
    }
}

/// Search box for the History header (the built-in iOS search bar needs the system title bar).
struct HeaderSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
