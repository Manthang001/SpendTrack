import SwiftUI
import UIKit

/// Standard iPhone colours: system backgrounds and greys, follows Light/Dark mode,
/// with colour used sparingly (category icons, green for money in, red for overspending).
enum Theme {
    /// Small tiles (category buttons, chips).
    static let tile = Color(.tertiarySystemFill)
    static let tileSelected = Color(.systemFill)
    static let stroke = Color(.separator)
    static let secondaryText = Color.secondary

    static let accent = Color.blue
    static let moneyIn = Color.green
    static let warning = Color.red

    /// Nothing custom: switches, bars and controls use the iOS defaults.
    static func applyUIKitAppearance() {}
}
