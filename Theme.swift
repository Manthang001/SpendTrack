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

    /// Black, opaque navigation and tab bars like Instagram's, blue switches.
    static func applyUIKitAppearance() {
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = .black
        nav.shadowColor = UIColor(white: 0.21, alpha: 1)
        nav.titleTextAttributes = [.foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = .black
        tab.shadowColor = UIColor(white: 0.21, alpha: 1)
        let grey = UIColor(white: 0.55, alpha: 1)
        for layout in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            layout.normal.iconColor = grey
            layout.normal.titleTextAttributes = [.foregroundColor: grey]
            layout.selected.iconColor = .white
            layout.selected.titleTextAttributes = [.foregroundColor: UIColor.white]
            layout.normal.badgeBackgroundColor = UIColor(red: 0.93, green: 0.29, blue: 0.34, alpha: 1)
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        UISwitch.appearance().onTintColor = UIColor(red: 0, green: 0.584, blue: 0.965, alpha: 1)
        UISegmentedControl.appearance().selectedSegmentTintColor = UIColor(white: 0.32, alpha: 1)
    }
}
