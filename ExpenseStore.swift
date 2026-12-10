import Foundation
import SwiftData
import UserNotifications

// MARK: - Shared SwiftData container (used by the app AND by Shortcuts intents)

@MainActor
enum DataStore {
    static let container: ModelContainer = {
        let schema = Schema([Expense.self, Trip.self, SpendCategory.self, BankAccount.self, PayeeRule.self])
        do {
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)])
            seedIfNeeded(container.mainContext)
            return container
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }()

    private static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<SpendCategory>())) ?? 0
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
}

// MARK: - Navigation state that intents / notifications can poke

struct ExpenseRef: Identifiable, Hashable { let id: UUID }

enum AppTab: Hashable { case home, history, trips, insights, settings }

@MainActor
@Observable
final class Router {
    static let shared = Router()
    var tab: AppTab = .home
    var categorizeTarget: ExpenseRef?
    var showAddExpense = false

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

    /// Turns a bank SMS into a pending UPI expense (or detects it's a duplicate / not a debit).
    static func logUPI(message: String, context: ModelContext) -> LogResult {
        let accounts = (try? context.fetch(FetchDescriptor<BankAccount>())) ?? []
        let ownIDs = accounts.flatMap(\.upiIDs)

        guard let parsed = SMSParser.parse(message, ownUPIIDs: ownIDs) else {
            return .ignored("Not a debit message")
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
            trip: trip(for: .now, context: context)
        )

        // If you've paid this person before, pre-fill the name (category still asked unless you chose to remember it).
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
        return recent.first { $0.method == .upi }
    }

    /// The trip a payment made at `date` belongs to: the active trip, or any trip whose dates cover it.
    static func trip(for date: Date, context: ModelContext) -> Trip? {
        let trips = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        if let active = trips.first(where: { $0.isActive && date >= Calendar.current.startOfDay(for: $0.startDate) }) {
            return active
        }
        return trips.first { $0.endDate != nil && $0.contains(date) }
    }

    static func activeTrip(context: ModelContext) -> Trip? {
        var d = FetchDescriptor<Trip>(predicate: #Predicate { $0.isActive })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    static func ruleKey(for expense: Expense) -> String? {
        if let vpa = expense.payeeVPA, !vpa.isEmpty { return vpa.lowercased() }
        let name = expense.payee.trimmingCharacters(in: .whitespaces).lowercased()
        return name.isEmpty ? nil : name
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
        var out = "Date,Amount,Payee,UPI ID,Category,Sub-category,Method,Trip,Note,UPI Ref\n"
        for e in expenses.sorted(by: { $0.date < $1.date }) {
            out += [f.string(from: e.date), String(format: "%.2f", e.amount), esc(e.payee), esc(e.payeeVPA ?? ""),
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
        content.title = "\(expense.amount.inr) paid to \(expense.displayPayee)"
        content.body = "Tap to choose a category."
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
