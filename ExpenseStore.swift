import Foundation
import SwiftData
import UserNotifications

// MARK: - Shared SwiftData container (used by the app AND by Shortcuts intents)

@MainActor
enum DataStore {
    static let container: ModelContainer = {
        let schema = Schema([Expense.self, Trip.self, SpendCategory.self, BankAccount.self, PayeeRule.self, SplitShare.self])
        do {
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)])
            seedIfNeeded(container.mainContext)
            return container
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }()

    private static func seedIfNeeded(_ context: ModelContext) {
        seedIncomeCategoriesIfNeeded(context)
        let count = (try? context.fetchCount(FetchDescriptor<SpendCategory>(predicate: #Predicate { !$0.isIncome }))) ?? 0
        guard count == 0 else { return }
        var order = 0
        for group in SpendCategory.defaults {
            context.insert(SpendCategory(name: group.0, icon: group.1, colorHex: group.2, sortOrder: order))
            order += 1
            for sub in group.3 {
                context.insert(SpendCategory(name: sub.0, icon: sub.1, colorHex: group.2, sortOrder: order, parentName: group.0))
                order += 1
            }
        }
        try? context.save()
    }

    /// Adds income categories (also for people who installed an earlier version without them).
    private static func seedIncomeCategoriesIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<SpendCategory>(predicate: #Predicate { $0.isIncome }))) ?? 0
        guard count == 0 else { return }
        for (i, c) in SpendCategory.incomeDefaults.enumerated() {
            context.insert(SpendCategory(name: c.0, icon: c.1, colorHex: c.2, sortOrder: 1000 + i, isIncome: true))
        }
        try? context.save()
    }
}

// MARK: - Navigation state that intents / notifications can poke

struct ExpenseRef: Identifiable, Hashable { let id: UUID }

/// Tabs in the bottom bar. `add` is the + button: it opens the add menu instead of a page.
enum AppTab: Hashable { case home, history, add, trips, insights }

@MainActor
@Observable
final class Router {
    static let shared = Router()
    var tab: AppTab = .home
    var categorizeTarget: ExpenseRef?
    var showAddExpense = false
    /// Payment method the add form opens with (set by the Shortcuts / Action button actions).
    var addMethod: PaymentMethod = .upi
    /// Spent or Received for the add form.
    var addKind: TxKind = .expense
    /// The + button's "what do you want to add?" sheet.
    var showAddChooser = false
    /// Chosen in that sheet; opened once the sheet has finished sliding away (smooth hand-over).
    var pendingAdd: (method: PaymentMethod, kind: TxKind)?
    var showSettings = false

    func startAdding(_ method: PaymentMethod, kind: TxKind = .expense) {
        addMethod = method
        addKind = kind
        showAddExpense = true
    }

    func categorize(_ uid: UUID) {
        tab = .home
        categorizeTarget = ExpenseRef(id: uid)
    }
}

// MARK: - Business logic

enum LogResult {
    case created(Expense)
    case duplicate(Expense)
    case ignored(String)
}

@MainActor
enum ExpenseService {

    /// Turns a bank SMS into a pending UPI payment or money-received entry
    /// (or detects it's a duplicate / not a transaction).
    static func logUPI(message: String, context: ModelContext) -> LogResult {
        let accounts = (try? context.fetch(FetchDescriptor<BankAccount>())) ?? []
        let ownIDs = accounts.flatMap(\.upiIDs)

        guard let parsed = SMSParser.parse(message, ownUPIIDs: ownIDs) else {
            return .ignored("Not a payment message")
        }

        if let dup = findDuplicate(parsed, context: context) {
            return .duplicate(dup)
        }

        // Which of your accounts was this? (matches last digits from SMS)
        let account = accounts.first { acc in
            guard let l4 = parsed.accountLast4, !acc.last4.isEmpty else { return false }
            return l4.hasSuffix(acc.last4) || acc.last4.hasSuffix(l4)
        }

        let expense = Expense(
            amount: parsed.amount,
            date: .now,
            payee: parsed.payeeName ?? "",
            payeeVPA: parsed.payeeVPA,
            method: .upi,
            upiRef: parsed.reference,
            accountLast4: account?.last4 ?? parsed.accountLast4,
            rawMessage: message,
            // Trips only collect spending, not money received.
            trip: parsed.isDebit ? trip(for: .now, context: context) : nil,   // swaps/income never join a trip
            kind: parsed.isDebit ? .expense : .income
        )

        // If you've dealt with this person before, pre-fill their name.
        if let rule = rule(for: expense, context: context) {
            if !rule.payeeName.isEmpty { expense.payee = rule.payeeName }
        }

        context.insert(expense)
        try? context.save()
        return .created(expense)
    }

    static func findDuplicate(_ p: ParsedPayment, context: ModelContext) -> Expense? {
        if let ref = p.reference {
            let refOpt: String? = ref
            var d = FetchDescriptor<Expense>(predicate: #Predicate { $0.upiRef == refOpt })
            d.fetchLimit = 1
            if let hit = try? context.fetch(d).first { return hit }
        }
        // Same amount within 3 minutes = same payment (e.g. two automations fired).
        let since = Date.now.addingTimeInterval(-180)
        let amount = p.amount
        let d = FetchDescriptor<Expense>(predicate: #Predicate { $0.createdAt >= since && $0.amount == amount })
        let recent = (try? context.fetch(d)) ?? []
        let kind: TxKind = p.isDebit ? .expense : .income
        return recent.first { $0.method == .upi && $0.kind == kind }
    }

    /// The trip a payment made at `date` belongs to: the active trip, or any trip whose dates cover it.
    static func trip(for date: Date, context: ModelContext) -> Trip? {
        closeFinishedOutings(context: context)
        let cal = Calendar.current
        let trips = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        if let active = trips.first(where: { t in
            guard t.isActive, date >= cal.startOfDay(for: t.startDate) else { return false }
            // An outing only covers the day it started.
            return !t.isOuting || cal.isDate(date, inSameDayAs: t.startDate)
        }) {
            return active
        }
        return trips.first { $0.endDate != nil && $0.contains(date) }
    }

    /// Outings last one day: an outing still "active" from an earlier day is closed at the end of that day.
    static func closeFinishedOutings(context: ModelContext) {
        let cal = Calendar.current
        let all = (try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.isActive }))) ?? []
        var changed = false
        for t in all where t.isOuting && !cal.isDateInToday(t.startDate) {
            t.isActive = false
            t.endDate = t.startDate   // contains() treats the end date as the whole day
            changed = true
        }
        if changed { try? context.save() }
    }

    /// Starts a one-day outing right now (ends any other active trip/outing).
    @discardableResult
    static func startOuting(name: String, companions: [String], budget: Double?, context: ModelContext) -> Trip {
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Outing · " + Date.now.formatted(.dateTime.day().month(.abbreviated))
            : name.trimmingCharacters(in: .whitespaces)
        let outing = Trip(name: title, startDate: .now, budget: budget, isOuting: true, companions: companions)
        context.insert(outing)
        setActive(outing, context: context)
        return outing
    }

    /// Splits every payment in a trip/outing that isn't split yet equally between you and the companions.
    /// Returns how many payments were split.
    @discardableResult
    static func splitEqually(_ trip: Trip, context: ModelContext) -> Int {
        let people = trip.companions.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !people.isEmpty else { return 0 }
        var count = 0
        for e in trip.payments where e.splits.isEmpty {
            let each = (e.amount / Double(people.count + 1) * 100).rounded() / 100
            for name in people {
                let share = SplitShare(personName: name, amount: each)
                context.insert(share)
                share.expense = e
            }
            count += 1
        }
        try? context.save()
        return count
    }

    static func activeTrip(context: ModelContext) -> Trip? {
        var d = FetchDescriptor<Trip>(predicate: #Predicate { $0.isActive })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    /// Rules are kept separately for money out and money in, so a friend you pay for food
    /// and who also pays you back doesn't get the wrong category suggested.
    static func ruleKey(for expense: Expense) -> String? {
        let prefix = expense.isIncome ? "in:" : ""
        if let vpa = expense.payeeVPA, !vpa.isEmpty { return prefix + vpa.lowercased() }
        let name = expense.payee.trimmingCharacters(in: .whitespaces).lowercased()
        return name.isEmpty ? nil : prefix + name
    }

    static func rule(for expense: Expense, context: ModelContext) -> PayeeRule? {
        guard let key = ruleKey(for: expense) else { return nil }
        var d = FetchDescriptor<PayeeRule>(predicate: #Predicate { $0.key == key })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    static func remember(_ expense: Expense, context: ModelContext) {
        guard let key = ruleKey(for: expense), let cat = expense.categoryName else { return }
        if let existing = rule(for: expense, context: context) {
            existing.payeeName = expense.payee
            existing.categoryName = cat
            existing.updatedAt = .now
        } else {
            context.insert(PayeeRule(key: key, payeeName: expense.payee, categoryName: cat))
        }
    }

    // MARK: Splits

    /// Marks shares as paid back by a received payment, and makes that payment a repayment (not income).
    static func settle(_ shares: [SplitShare], with credit: Expense, context: ModelContext) {
        for share in shares {
            share.isSettled = true
            share.settledAt = credit.date
            share.settlement = credit
            share.settledVia = "UPI"
        }
        credit.isSettlement = true
        credit.categoryName = SpendCategory.repaymentName
        try? context.save()
    }

    /// Marks shares as paid back without a linked transaction. `via` is "Cash" or "UPI".
    static func settleManually(_ shares: [SplitShare], via: String, context: ModelContext) {
        for share in shares {
            share.isSettled = true
            share.settledAt = .now
            share.settledVia = via
        }
        try? context.save()
    }

    /// Deletes a transaction. If it was a friend paying you back, those splits become unpaid again.
    static func delete(_ expense: Expense, context: ModelContext) {
        for share in Array(expense.settledShares) {
            share.isSettled = false
            share.settledAt = nil
            share.settlement = nil
            share.settledVia = nil
        }
        context.delete(expense)
        try? context.save()
    }

    static func unsettle(_ share: SplitShare, context: ModelContext) {
        if let credit = share.settlement, credit.settledShares.count <= 1 {
            // That credit no longer pays anything back: put it back in the "needs category" list.
            credit.isSettlement = false
            credit.categoryName = nil
        }
        share.isSettled = false
        share.settledAt = nil
        share.settlement = nil
        share.settledVia = nil
        try? context.save()
    }

    /// Unsettled shares, best matches for this credit first (same amount, then same person).
    static func openShares(matching credit: Expense, context: ModelContext) -> [SplitShare] {
        let all = (try? context.fetch(FetchDescriptor<SplitShare>(predicate: #Predicate { !$0.isSettled }))) ?? []
        let payer = credit.payee.lowercased()
        func score(_ s: SplitShare) -> Int {
            var points = 0
            if abs(s.amount - credit.amount) < 0.5 { points += 2 }
            let name = s.personName.lowercased()
            if !payer.isEmpty && !name.isEmpty && (payer.contains(name) || name.contains(payer)) { points += 3 }
            return points
        }
        return all.sorted { (score($0), $0.expense?.date ?? .distantPast) > (score($1), $1.expense?.date ?? .distantPast) }
    }

    /// Everyone you've split with before, most recent first (for quick picking).
    static func knownPeople(context: ModelContext) -> [String] {
        let all = (try? context.fetch(FetchDescriptor<SplitShare>())) ?? []
        var seen = Set<String>()
        var names: [String] = []
        for s in all.sorted(by: { ($0.expense?.date ?? .distantPast) > ($1.expense?.date ?? .distantPast) }) {
            let key = s.personName.lowercased()
            if !key.isEmpty && !seen.contains(key) { seen.insert(key); names.append(s.personName) }
        }
        return names
    }

    static func setActive(_ trip: Trip, context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        for t in all where t !== trip { t.isActive = false }
        trip.isActive = true
        trip.endDate = nil
        try? context.save()
    }

    static func end(_ trip: Trip, context: ModelContext) {
        trip.isActive = false
        trip.endDate = .now
        try? context.save()
    }

    static func csv(_ expenses: [Expense], categories: [SpendCategory]) -> String {
        func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        let f = ISO8601DateFormatter()
        var out = "Date,Type,Amount,Your Share,Split With,Payee or Payer,UPI ID,Category,Sub-category,Method,Trip,Note,UPI Ref\n"
        for e in expenses.sorted(by: { $0.date < $1.date }) {
            let splitWith = e.splits.map { share -> String in
                let amt = String(format: "%.2f", share.amount)
                return share.isSettled ? "\(share.personName) \(amt) (paid)" : "\(share.personName) \(amt)"
            }.joined(separator: "; ")
            let type = e.isTransfer ? (e.method == .cash ? "UPI to Cash" : "Cash to UPI")
                : e.isIncome ? (e.isSettlement ? "Repayment" : "Received") : "Spent"
            out += [f.string(from: e.date), type, String(format: "%.2f", e.amount),
                    e.kind == .expense ? String(format: "%.2f", e.myShare) : "", esc(splitWith),
                    esc(e.payee), esc(e.payeeVPA ?? ""),
                    esc(categories.broadName(for: e.categoryName)),
                    esc(categories.named(e.categoryName)?.parentName != nil ? (e.categoryName ?? "") : ""), e.methodRaw, esc(e.trip?.name ?? ""),
                    esc(e.note), e.upiRef ?? ""].joined(separator: ",") + "\n"
        }
        return out
    }
}

// MARK: - Local notifications ("₹250 to Zomato – tap to categorise")

@MainActor
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func notifyPending(_ expense: Expense) {
        let content = UNMutableNotificationContent()
        if expense.isIncome {
            content.title = "\(expense.amount.inr) received from \(expense.displayPayee)"
            content.body = "Tap to say what it was, or mark it as a friend paying you back."
        } else {
            content.title = "\(expense.amount.inr) paid to \(expense.displayPayee)"
            content.body = "Tap to choose a category or split it."
        }
        content.sound = .default
        content.userInfo = ["uid": expense.uid.uuidString]
        let req = UNNotificationRequest(identifier: expense.uid.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let idString = response.notification.request.content.userInfo["uid"] as? String
        guard let idString, let uid = UUID(uuidString: idString) else { return }
        await MainActor.run { Router.shared.categorize(uid) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
