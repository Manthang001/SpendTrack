import Foundation
import SwiftData
import WidgetKit

/// Keeps the home-screen widget's numbers up to date.
@MainActor
enum WidgetSync {
    /// Writes this month's received / spent totals for the widget and asks iOS to redraw it.
    @discardableResult
    static func publish(received: Double, spent: Double) -> Bool {
        let monthStart = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
        let snapshot = WidgetSnapshot(received: received, spent: spent, monthStart: monthStart, updated: .now)
        guard snapshot.save() else { return false }
        WidgetCenter.shared.reloadAllTimelines()
        return true
    }

    /// Same, working the totals out from the database (used by the background Shortcuts action).
    @discardableResult
    static func update(context: ModelContext) -> Bool {
        guard let month = Period.month.interval(offset: 0) else { return false }
        let all = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
        let inMonth = all.filter { month.holds($0.date) }
        return publish(received: inMonth.reduce(0) { $0 + $1.income },
                       spent: inMonth.reduce(0) { $0 + $1.spend })
    }
}
