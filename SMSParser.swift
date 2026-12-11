import Foundation

/// What we could pull out of a bank / UPI SMS.
struct ParsedPayment: Equatable {
    var amount: Double
    var isDebit: Bool
    var payeeVPA: String?
    var payeeName: String?
    var reference: String?
    var accountLast4: String?
}

/// Heuristic parser for Indian bank debit and credit SMS (HDFC, SBI, ICICI, Axis, Kotak, etc.).
/// Formats vary a lot between banks, so everything except the amount is best-effort –
/// you can always fix the payee in the categorise screen, and the app remembers it.
enum SMSParser {

    static func parse(_ raw: String, ownUPIIDs: [String] = []) -> ParsedPayment? {
        let text = raw.replacingOccurrences(of: "\n", with: " ")
        let lower = text.lowercased()

        // Ignore OTPs, collect requests and "will be credited" promos.
        if lower.contains("otp") && !lower.contains("debited") && !lower.contains("credited") { return nil }
        if lower.contains("has requested") || lower.contains("collect request") { return nil }
        if lower.contains("will be credited") || lower.contains("get rs") || lower.contains("win rs") { return nil }

        guard let amount = firstAmount(in: text) else { return nil }

        // Work out the direction. "debited ... ; Swiggy credited" is still a debit, so strong
        // debit words win, then credit words, then weaker debit words.
        let strongDebit = ["debited", "sent rs", "sent inr", "sent ₹", "withdrawn", "spent", "trf to", "paid to"]
        let creditWords = ["credited", "received", "deposited"]
        let weakDebit = ["debit", "paid", "transferred", "txn of", "dr.", " dr "]
        let isDebit: Bool
        if strongDebit.contains(where: { lower.contains($0) }) {
            isDebit = true
        } else if creditWords.contains(where: { lower.contains($0) }) {
            isDebit = false
        } else if weakDebit.contains(where: { lower.contains($0) }) {
            isDebit = true
        } else {
            return nil
        }

        let own = Set(ownUPIIDs.map { $0.lowercased() })
        let vpas = matches(#"(?<![A-Za-z0-9._-])([A-Za-z0-9._-]{2,256}@[A-Za-z]{2,64})(?![A-Za-z0-9.]*\.[A-Za-z])"#, in: text)
            .map { $0.lowercased() }
        // For a debit this is who you paid; for a credit, who paid you. Never your own UPI ID.
        let otherVPA = vpas.first { !own.contains($0) }

        return ParsedPayment(
            amount: amount,
            isDebit: isDebit,
            payeeVPA: otherVPA,
            payeeName: isDebit ? payeeName(in: text) : payerName(in: text),
            reference: firstMatch(#"(?<!\d)(\d{12})(?!\d)"#, in: text),
            accountLast4: firstMatch(#"(?i)(?:a/c|acct|account|ac)\.?\s*(?:no\.?\s*)?[xX*]+\s?(\d{3,6})"#, in: text)
        )
    }

    /// Who sent the money, for credit SMS: "from RAHUL KUMAR", "(RAHUL KUMAR)", "by RAHUL on".
    private static func payerName(in text: String) -> String? {
        let patterns = [
            #"(?i)\bfrom\s+([A-Za-z][A-Za-z0-9 .&'-]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|using|at|for|to|dated|avl|bal)\b|[.,;(]|$)"#,
            #"\(([A-Za-z][A-Za-z .&'-]{1,40})\)"#,
            #"(?i)\bby\s+([A-Za-z][A-Za-z0-9 .&'-]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|using|at|for|dated)\b|[.,;(]|$)"#,
        ]
        let junk = ["vpa", "a/c", "ac ", "acct", "account", "your", "you", "upi", "bank", "mobile", "beneficiary",
                    "rs", "inr", "ref", "neft", "imps", "linked"]
        for p in patterns {
            for candidate in matches(p, in: text) {
                // Collapse double spaces ("CHANDAN  GUPTA" in SBI messages).
                let name = candidate.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                let l = name.lowercased()
                if name.contains("@") || junk.contains(where: { l.hasPrefix($0) }) || name.count < 2 { continue }
                return name.capitalized
            }
        }
        return nil
    }

    // MARK: - Pieces

    private static func firstAmount(in text: String) -> Double? {
        // "Rs.250.00", "INR 99", "₹1,200.50" – or SBI style "debited by 120.0"
        let s = firstMatch(#"(?i)(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#, in: text)
            ?? firstMatch(#"(?i)(?:debited|credited|sent|paid|spent|received)\s+(?:by|for|with|of)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#, in: text)
        guard let s, let value = Double(s.replacingOccurrences(of: ",", with: "")), value > 0 else { return nil }
        return value
    }

    private static func payeeName(in text: String) -> String? {
        let patterns = [
            // ICICI style: "...; ZOMATO credited."
            #";\s*([A-Za-z][A-Za-z0-9 .&'-]{1,40}?)\s+credited"#,
            // "To ZOMATO On 10/12/26", "trf to RAHUL KUMAR Refno", "paid to X via"
            #"(?i)\b(?:paid to|sent to|trf to|transfer to|to)\s+([A-Za-z][A-Za-z0-9 .&'-]{1,40}?)(?=\s+(?:on|via|ref|refno|upi|using|at|for|from|dated|avl|bal)\b|[.,;(]|$)"#,
            // "at AMAZON on"
            #"(?i)\bat\s+([A-Za-z][A-Za-z0-9 .&'-]{1,40}?)(?=\s+(?:on|via|ref|upi)\b|[.,;]|$)"#,
        ]
        let junk = ["vpa", "a/c", "ac ", "acct", "account", "your", "you", "upi", "bank", "mobile", "beneficiary"]
        for p in patterns {
            for candidate in matches(p, in: text) {
                // Collapse double spaces ("CHANDAN  GUPTA" in SBI messages).
                let name = candidate.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                let l = name.lowercased()
                if name.contains("@") || junk.contains(where: { l.hasPrefix($0) }) { continue }
                if name.count < 2 { continue }
                return name.capitalized
            }
        }
        return nil
    }

    // MARK: - Regex helpers (capture group 1)

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        matches(pattern, in: text).first
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let r = m.numberOfRanges > 1 ? m.range(at: 1) : m.range
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }
}
