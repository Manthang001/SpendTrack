import Foundation

/// Money in and out of your two "pockets": cash, and bank (UPI, card).
/// Unlike spending totals, this counts the FULL bill you paid (even if friends owe you part of it)
/// and every rupee that came back (repayments too), because it tracks where the money physically is.
struct MoneyFlow {
    var cashIn = 0.0
    var cashOut = 0.0
    var bankIn = 0.0
    var bankOut = 0.0

    var cashNet: Double { cashIn - cashOut }
    var bankNet: Double { bankIn - bankOut }

    /// - Parameters:
    ///   - transactions: everything to count (already filtered to the period you want)
    ///   - manualRepayments: split shares marked "paid back" by hand (no transaction of their own),
    ///     already filtered to the period
    static func compute(_ transactions: [Expense], manualRepayments: [SplitShare]) -> MoneyFlow {
        var f = MoneyFlow()
        for e in transactions {
            switch e.kind {
            case .expense:
                if e.isCashSide { f.cashOut += e.amount } else { f.bankOut += e.amount }
            case .income:
                if e.isCashSide { f.cashIn += e.amount } else { f.bankIn += e.amount }
            case .transfer:
                // method = where the money went
                if e.method == .cash { f.cashIn += e.amount; f.bankOut += e.amount }
                else { f.bankIn += e.amount; f.cashOut += e.amount }
            }
        }
        for share in manualRepayments where share.isSettled && share.settlement == nil {
            if share.settledVia == "Cash" { f.cashIn += share.amount } else { f.bankIn += share.amount }
        }
        return f
    }
}
