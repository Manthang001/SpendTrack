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

    /// Every place the real app group name can be found. SideStore/AltStore rename the group when they
    /// sign the app (e.g. adding your team ID), so the original name usually doesn't work on its own.
    ///  1. "ALTAppGroups" in Info.plist (set by AltStore/SideStore)
    ///  2. the provisioning profile inside the app (lists the groups the signature actually allows)
    ///  3. the same two from the main app when running inside the widget
    ///  4. the original name
    static var candidateGroups: [String] {
        var groups: [String] = []
        func add(_ list: [String]) {
            for g in list where !groups.contains(g) { groups.append(g) }
        }
        func addAll(from bundleURL: URL) {
            if let list = Bundle(url: bundleURL)?.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { add(list) }
            add(groupsInProvisioningProfile(of: bundleURL))
        }
        let url = Bundle.main.bundleURL
        addAll(from: url)
        if url.pathExtension == "appex" {
            // Inside the widget: also look at the main app (…/SpendTrack.app/PlugIns/X.appex).
            addAll(from: url.deletingLastPathComponent().deletingLastPathComponent())
        }
        add([baseGroup])
        return groups
    }

    /// Reads the app groups listed in a bundle's embedded.mobileprovision (a signed file with a plist inside).
    static func groupsInProvisioningProfile(of bundleURL: URL) -> [String] {
        let url = bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return [] }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        return groups.filter { !$0.contains("*") }
    }

    /// The first group this app (or widget) can actually open.
    static var workingGroup: String? {
        candidateGroups.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    }

    private static var fileURL: URL? {
        guard let group = workingGroup,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return dir.appendingPathComponent(fileName)
    }

    /// Short explanation for the Settings screen and the widget when something's wrong.
    static var status: String {
        guard let group = workingGroup else {
            return "No shared folder. Tried: " + candidateGroups.joined(separator: ", ")
        }
        guard let url = fileURL, FileManager.default.fileExists(atPath: url.path) else {
            return "Shared folder OK (\(group)), no numbers saved yet"
        }
        return "Working (\(group))"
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
