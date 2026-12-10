import Foundation
import SwiftData
import WidgetKit

/// Keeps the home-screen widget's numbers up to date.
@MainActor
enum WidgetSync {
    /// Writes this month's received / spent totals for the widget and asks iOS to redraw it.
    static func publish(received: Double, spent: Double) {
        let monthStart = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
        let snapshot = WidgetSnapshot(received: received, spent: spent, monthStart: monthStart, updated: .now)
        if snapshot.save() {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Same, working the totals out from the database (used by the background Shortcuts action).
    static func update(context: ModelContext) {
        guard let month = Period.month.interval(offset: 0) else { return }
        let all = (try? context.fetch(FetchDescriptor<Expense>())) ?? []
        let inMonth = all.filter { month.holds($0.date) }
        publish(received: inMonth.reduce(0) { $0 + $1.income },
                spent: inMonth.reduce(0) { $0 + $1.spend })
    }
}
