import Foundation

/// This month's totals, written by the app and read by the home-screen widget.
/// (Compiled into both the app and the widget.)
struct WidgetSnapshot: Codable {
    var received: Double
    var spent: Double
    /// Start of the month these totals belong to.
    var monthStart: Date
    var updated: Date

    static let baseGroup = "group.com.spendtrack.shared"
    private static let fileName = "widget-snapshot.json"

    static let sample = WidgetSnapshot(received: 12_500, spent: 8_240,
                                       monthStart: Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now,
                                       updated: .now)

    /// SideStore/AltStore rename app groups when they sign the app and list the real names
    /// under "ALTAppGroups" in Info.plist, so check those first, then the original name.
    private static var candidateGroups: [String] {
        var groups: [String] = []
        func add(_ bundle: Bundle?) {
            if let list = bundle?.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { groups += list }
        }
        add(.main)
        let url = Bundle.main.bundleURL
        if url.pathExtension == "appex" {
            // Inside the widget: also look at the main app (…/SpendTrack.app/PlugIns/X.appex).
            add(Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent()))
        }
        groups.append(baseGroup)
        return groups
    }

    private static var fileURL: URL? {
        for group in candidateGroups {
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                return dir.appendingPathComponent(fileName)
            }
        }
        return nil
    }

    static func load() -> WidgetSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns false if the shared folder isn't available (app group missing after signing).
    @discardableResult
    func save() -> Bool {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// Totals for the month containing `date`. A snapshot from an earlier month means
    /// nothing has been logged since the month changed, so both are zero.
    func totals(for date: Date) -> (received: Double, spent: Double) {
        let cal = Calendar.current
        if cal.isDate(monthStart, equalTo: date, toGranularity: .month) {
            return (received, spent)
        }
        return (0, 0)
    }

    static func rupees(_ value: Double) -> String {
        value.formatted(.currency(code: "INR").locale(Locale(identifier: "en_IN")).precision(.fractionLength(0)))
    }
}
