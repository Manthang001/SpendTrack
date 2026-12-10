import SwiftUI
import UIKit

/// Black, white and grey only: black background, white text, grey tiles.
enum Theme {
    static let background = Color.black
    /// Tiles inside list rows (category buttons, chips).
    static let tile = Color(hex: "#262626")
    /// Selected tile.
    static let tileSelected = Color(hex: "#3A3A3A")
    static let stroke = Color(hex: "#363636")
    static let secondaryText = Color(hex: "#A8A8A8")

    // Fully monochrome: these used to be colours, now they're white / grey.
    /// Switch tracks, badges, "selected" marks.
    static let pop = Color(white: 0.45)
    /// Money received (shown with a "+" sign instead of green).
    static let moneyIn = Color.white
    /// Over budget / negative net (shown with wording and a "−" sign instead of red).
    static let warning = Color.white

    /// Only small UIKit tweaks: grey switches, badges and segmented controls.
    /// Navigation and tab bars are left to iOS so they look right on every iOS version.
    static func applyUIKitAppearance() {
        UISwitch.appearance().onTintColor = UIColor(white: 0.45, alpha: 1)
        UITabBarItem.appearance().badgeColor = UIColor(white: 0.35, alpha: 1)
        UISegmentedControl.appearance().selectedSegmentTintColor = UIColor(white: 0.32, alpha: 1)
    }
}
