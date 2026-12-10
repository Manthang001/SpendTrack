import AppIntents
import SwiftData
import Foundation

// These actions show up in the Shortcuts app under "SpendTrack".
// Hook "Log UPI Payment" to a Messages automation (see README) so every bank debit SMS
// immediately asks you for the category and payee.

/// Opens SpendTrack straight onto the "what was this for?" screen.
struct LogUPIPaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "Log UPI Payment"
    static let description = IntentDescription("Reads a bank SMS (payment or money received), saves it and opens SpendTrack so you can label it.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Message text")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let result = ExpenseService.logUPI(message: message, context: DataStore.container.mainContext)
        switch result {
        case .created(let e), .duplicate(let e):
            if e.isPending { Router.shared.categorize(e.uid) }
        case .ignored:
            break
        }
        return .result()
    }
}

/// Same as above but stays in the background and sends a notification instead
/// (useful if the phone is locked or you don't want to be pulled out of your UPI app).
struct LogUPIPaymentQuietlyIntent: AppIntent {
    static let title: LocalizedStringResource = "Log UPI Payment (Notify)"
    static let description = IntentDescription("Reads a bank SMS (payment or money received), saves it and sends a notification you can tap to label it.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Message text")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = ExpenseService.logUPI(message: message, context: DataStore.container.mainContext)
        switch result {
        case .created(let e):
            NotificationManager.shared.notifyPending(e)
            return .result(dialog: "Logged \(e.amount.inr)")
        case .duplicate:
            return .result(dialog: "Already logged")
        case .ignored(let why):
            return .result(dialog: "\(why)")
        }
    }
}

/// Opens the app on the "add expense" form (defaults to cash).
struct AddCashExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Cash Expense"
    static let description = IntentDescription("Opens SpendTrack to add a cash payment.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.tab = .home
        Router.shared.showAddExpense = true
        return .result()
    }
}

struct SpendTrackShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddCashExpenseIntent(),
                    phrases: ["Add cash expense in \(.applicationName)",
                              "Log cash in \(.applicationName)"],
                    shortTitle: "Add Cash Expense",
                    systemImageName: "banknote")
    }
}
