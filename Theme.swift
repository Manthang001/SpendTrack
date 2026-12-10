import SwiftUI
import UIKit

/// Instagram-style dark theme: black background, white text, grey tiles, very few colour pops.
enum Theme {
    static let background = Color.black
    /// Tiles inside list rows (category buttons, chips).
    static let tile = Color(hex: "#262626")
    /// Selected tile.
    static let tileSelected = Color(hex: "#3A3A3A")
    static let stroke = Color(hex: "#363636")
    static let secondaryText = Color(hex: "#A8A8A8")

    // The only colour pops.
    static let pop = Color(hex: "#0095F6")        // Instagram blue: switches, links
    static let moneyIn = Color(hex: "#3DDC84")    // received
    static let warning = Color(hex: "#ED4956")    // over budget / negative net
    /// Instagram's gradient, used on charts and progress bars.
    static let gradient = LinearGradient(
        colors: [Color(hex: "#FEDA75"), Color(hex: "#FA7E1E"), Color(hex: "#D62976"),
                 Color(hex: "#962FBF"), Color(hex: "#4F5BD5")],
        startPoint: .bottomLeading, endPoint: .topTrailing)

    /// Only small UIKit tweaks: blue switches and grey segmented controls.
    /// Navigation and tab bars are left to iOS so they look right on every iOS version.
    static func applyUIKitAppearance() {
        UISwitch.appearance().onTintColor = UIColor(red: 0, green: 0.584, blue: 0.965, alpha: 1)
        UISegmentedControl.appearance().selectedSegmentTintColor = UIColor(white: 0.32, alpha: 1)
    }
}
