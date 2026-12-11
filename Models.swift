import Foundation
import SwiftData
import SwiftUI

// MARK: - Payment method

enum PaymentMethod: String, Codable, CaseIterable, Identifiable {
    case upi = "UPI"
    case cash = "Cash"
    case card = "Card"
    case other = "Other"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .upi: return "qrcode"
        case .cash: return "banknote"
        case .card: return "creditcard"
        case .other: return "ellipsis.circle"
        }
    }
}

// MARK: - Money out vs money in

enum TxKind: String, Codable, CaseIterable, Identifiable {
    case expense = "Spent"
    case income = "Received"
    var id: String { rawValue }
}

// MARK: - Expense (one transaction: a payment, or money received)

@Model
final class Expense {
    var uid: UUID = UUID()
    var amount: Double = 0
    var date: Date = Date()
    var payee: String = ""
    var payeeVPA: String?
    /// nil means "not categorised yet" – shows up in the pending list.
    var categoryName: String?
    var note: String = ""
    var methodRaw: String = PaymentMethod.cash.rawValue
    var upiRef: String?
    var accountLast4: String?
    var rawMessage: String?
    var createdAt: Date = Date()
    var trip: Trip?
    /// "Spent" or "Received". Old records default to Spent.
    var kindRaw: String = "Spent"
    /// A received payment that is a friend paying you back for a split (not counted as income).
    var isSettlement: Bool = false
    /// Friends' shares of this payment (they owe you these).
    @Relationship(deleteRule: .cascade, inverse: \SplitShare.expense)
    var splits: [SplitShare] = []
    /// For a settlement credit: the shares this money paid back.
    @Relationship(deleteRule: .nullify, inverse: \SplitShare.settlement)
    var settledShares: [SplitShare] = []

    init(amount: Double,
         date: Date = .now,
         payee: String = "",
         payeeVPA: String? = nil,
         categoryName: String? = nil,
         note: String = "",
         method: PaymentMethod,
         upiRef: String? = nil,
         accountLast4: String? = nil,
         rawMessage: String? = nil,
         trip: Trip? = nil,
         kind: TxKind = .expense) {
        self.uid = UUID()
        self.amount = amount
        self.date = date
        self.payee = payee
        self.payeeVPA = payeeVPA
        self.categoryName = categoryName
        self.note = note
        self.methodRaw = method.rawValue
        self.upiRef = upiRef
        self.accountLast4 = accountLast4
        self.rawMessage = rawMessage
        self.createdAt = .now
        self.trip = trip
        self.kindRaw = kind.rawValue
    }

    var kind: TxKind {
        get { TxKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var isIncome: Bool { kind == .income }

    /// What friends owe you for this payment (settled or not).
    var othersShare: Double { splits.reduce(0) { $0 + $1.amount } }

    /// Your own part of the payment.
    var myShare: Double { max(0, amount - othersShare) }

    /// What friends still haven't paid back.
    var owedToMe: Double { splits.filter { !$0.isSettled }.reduce(0) { $0 + $1.amount } }

    /// Counts towards spending totals: only your share of payments.
    var spend: Double { kind == .expense ? myShare : 0 }

    /// Counts towards income totals: money received that isn't a split repayment.
    var income: Double { (kind == .income && !isSettlement) ? amount : 0 }

    var method: PaymentMethod {
        get { PaymentMethod(rawValue: methodRaw) ?? .other }
        set { methodRaw = newValue.rawValue }
    }

    var isPending: Bool { categoryName == nil }

    var displayPayee: String {
        if !payee.isEmpty { return payee }
        if let vpa = payeeVPA, !vpa.isEmpty { return vpa }
        return method == .cash ? "Cash" : "Unknown"
    }
}

// MARK: - Trip

@Model
final class Trip {
    var uid: UUID = UUID()
    var name: String = ""
    var startDate: Date = Date()
    var endDate: Date?
    var isActive: Bool = false
    var budget: Double?
    @Relationship(deleteRule: .nullify, inverse: \Expense.trip)
    var expenses: [Expense] = []

    init(name: String, startDate: Date = .now, endDate: Date? = nil, isActive: Bool = false, budget: Double? = nil) {
        self.uid = UUID()
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
        self.isActive = isActive
        self.budget = budget
    }

    /// Your spending on the trip (your share of split payments, no income).
    var total: Double { expenses.reduce(0) { $0 + $1.spend } }

    var dateRangeText: String {
        let f = Date.FormatStyle().day().month(.abbreviated)
        let start = startDate.formatted(f)
        if let end = endDate { return "\(start) – \(end.formatted(f))" }
        return isActive ? "\(start) – now" : start
    }

    func contains(_ date: Date) -> Bool {
        let cal = Calendar.current
        let start = cal.startOfDay(for: startDate)
        if let end = endDate {
            let endOfDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: end)) ?? end
            return date >= start && date < endOfDay
        }
        return isActive && date >= start
    }
}

// MARK: - Category (two levels: broad group → optional sub-category)

@Model
final class SpendCategory {
    @Attribute(.unique) var name: String = ""
    var icon: String = "tag"
    var colorHex: String = "#8E8E93"
    var sortOrder: Int = 0
    /// true for income categories (Pocket Money, Refund…).
    var isIncome: Bool = false
    /// nil = broad category (Food, Shopping…). Otherwise the broad category this belongs to.
    var parentName: String?

    init(name: String, icon: String, colorHex: String, sortOrder: Int, parentName: String? = nil, isIncome: Bool = false) {
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.parentName = parentName
        self.isIncome = isIncome
    }

    /// Name used for credits that are a friend paying back a split.
    static let repaymentName = "Split Repayment"

    static let incomeDefaults: [(String, String, String)] = [
        ("Pocket Money", "wallet.pass", "#34C759"),
        ("Salary & Stipend", "briefcase", "#30B0C7"),
        ("Refund", "arrow.uturn.backward.circle", "#007AFF"),
        ("Cashback & Rewards", "giftcard", "#FF9500"),
        ("Gift Received", "gift", "#AF52DE"),
        ("Interest", "percent", "#5856D6"),
        ("Sold Something", "tag", "#A2845E"),
        ("Other Income", "plus.circle", "#8E8E93"),
    ]

    var color: Color { Color(hex: colorHex) }
    var isBroad: Bool { parentName == nil }

    /// Broad categories with their sub-categories: (name, icon, colour, [(sub name, sub icon)])
    static let defaults: [(String, String, String, [(String, String)])] = [
        ("Food", "fork.knife", "#FF9500", [
            ("Restaurants", "fork.knife.circle"), ("Food Delivery", "takeoutbag.and.cup.and.straw"),
            ("Groceries", "cart"), ("Snacks & Chai", "cup.and.saucer"), ("Mess & Canteen", "building.2")]),
        ("Entertainment", "film", "#AF52DE", [
            ("Movies", "popcorn"), ("Subscriptions", "play.tv"), ("Games", "gamecontroller"),
            ("Events & Concerts", "music.mic"), ("Outings", "figure.walk")]),
        ("Shopping", "bag", "#FF2D55", [
            ("Clothes & Shoes", "tshirt"), ("Electronics", "headphones"), ("Online Orders", "shippingbox"),
            ("Household", "house"), ("Stationery", "pencil")]),
        ("Transport", "car", "#007AFF", [
            ("Cab & Auto", "car.fill"), ("Fuel", "fuelpump"), ("Bus & Metro", "bus"), ("Parking & Tolls", "parkingsign")]),
        ("Bills & Recharge", "bolt", "#FFCC00", [
            ("Mobile Recharge", "phone"), ("Internet", "wifi"), ("Electricity", "bolt.fill"), ("Rent", "key")]),
        ("Health", "cross.case", "#FF3B30", [
            ("Medicines", "pills"), ("Doctor", "stethoscope"), ("Gym & Fitness", "dumbbell")]),
        ("Education", "book", "#5856D6", [
            ("Fees", "graduationcap"), ("Books & Courses", "books.vertical"), ("Printing", "printer")]),
        ("Travel", "airplane", "#30B0C7", [
            ("Flights", "airplane.departure"), ("Trains", "tram"), ("Hotels & Stays", "bed.double"), ("Sightseeing", "camera")]),
        ("Personal", "person", "#FF6482", [
            ("Personal Care", "scissors"), ("Gifts", "gift"), ("Friends & Splits", "person.2"), ("Donations", "heart")]),
        ("Other", "ellipsis.circle", "#8E8E93", []),
    ]
}

// MARK: - Split: one friend's share of a payment you made

@Model
final class SplitShare {
    var uid: UUID = UUID()
    var personName: String = ""
    var amount: Double = 0
    var isSettled: Bool = false
    var settledAt: Date?
    /// How it was paid back: "Cash" or "UPI" (nil if not paid back yet).
    var settledVia: String?
    /// The payment this share belongs to.
    var expense: Expense?
    /// The money-received transaction that paid it back (nil if settled in cash or not yet paid).
    var settlement: Expense?

    init(personName: String, amount: Double) {
        self.uid = UUID()
        self.personName = personName
        self.amount = amount
    }
}

// MARK: - Bank account with several UPI IDs

@Model
final class BankAccount {
    var uid: UUID = UUID()
    var name: String = ""
    /// Last digits of the account number as they appear in bank SMS (e.g. "1234").
    var last4: String = ""
    /// All UPI IDs linked to this account, e.g. ["you@okhdfcbank", "98xxxxxx@ybl", "you@paytm"].
    var upiIDs: [String] = []

    init(name: String, last4: String, upiIDs: [String] = []) {
        self.uid = UUID()
        self.name = name
        self.last4 = last4
        self.upiIDs = upiIDs
    }
}

// MARK: - Remembered payee → name + category

@Model
final class PayeeRule {
    @Attribute(.unique) var key: String = ""   // lower-cased VPA, or payee name if no VPA
    var payeeName: String = ""
    var categoryName: String = ""
    var updatedAt: Date = Date()

    init(key: String, payeeName: String, categoryName: String) {
        self.key = key.lowercased()
        self.payeeName = payeeName
        self.categoryName = categoryName
        self.updatedAt = .now
    }
}
