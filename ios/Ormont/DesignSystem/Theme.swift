import SwiftUI
import UIKit

/// The palette and measures of the app. Screens take colours and spacing from here only.
enum Theme {
  static let background = Color(light: 0xF6F2EA, dark: 0x0F0E0C)
  static let surface = Color(light: 0xFFFDF8, dark: 0x1A1815)
  static let ink = Color(light: 0x171512, dark: 0xF3EDE1)
  static let secondary = Color(light: 0x6B645A, dark: 0xA89F91)
  static let hairline = Color(light: 0xE3DCCF, dark: 0x2C2823)
  static let accent = Color(light: 0x89672D, dark: 0xD2AE6D)
  /// Text and symbols placed on an accent fill.
  static let onAccent = Color(light: 0xFFFDF8, dark: 0x0F0E0C)
  /// Behind the white label that iOS gives a swipe action.
  static let swipeAction = Color(light: 0x89672D, dark: 0x89672D)
  static let negative = Color(light: 0xA23B2E, dark: 0xE07A6B)

  static let radius: CGFloat = 12
  /// Forms and text columns stop growing here, so lines stay readable on iPad.
  static let readableWidth: CGFloat = 480

  enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 40
  }

  /// SwiftUI has no modifier for navigation bar fonts.
  @MainActor static func applyNavigationTitleFonts() {
    func serif(_ style: UIFont.TextStyle) -> UIFont {
      let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
        .withDesign(.serif)!
        .withSymbolicTraits(.traitBold)!
      return UIFont(descriptor: descriptor, size: 0)
    }
    UINavigationBar.appearance().largeTitleTextAttributes = [.font: serif(.largeTitle)]
    UINavigationBar.appearance().titleTextAttributes = [.font: serif(.headline)]
  }
}

extension Font {
  static let display = Font.system(.largeTitle, design: .serif, weight: .semibold)
  static let heading = Font.system(.title3, design: .serif, weight: .semibold)
  static let heroAmount = Font.system(.largeTitle, design: .serif, weight: .semibold).monospacedDigit()
  static let amount = Font.system(.body, design: .serif, weight: .medium).monospacedDigit()
}

extension Color {
  fileprivate init(light: UInt32, dark: UInt32) {
    self.init(
      uiColor: UIColor { traits in
        let hex = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat((hex >> 16) & 0xFF) / 255,
          green: CGFloat((hex >> 8) & 0xFF) / 255,
          blue: CGFloat(hex & 0xFF) / 255,
          alpha: 1
        )
      }
    )
  }
}

extension CategoryColor {
  var color: Color {
    switch self {
    case .brass: Theme.accent
    case .terracotta: Color(light: 0xA4502F, dark: 0xE39272)
    case .rose: Color(light: 0x9B3F5C, dark: 0xE590A8)
    case .plum: Color(light: 0x6D4A86, dark: 0xBE9BD6)
    case .slate: Color(light: 0x46607A, dark: 0x9DB7D1)
    case .teal: Color(light: 0x1F6B68, dark: 0x6FC2BD)
    case .sage: Color(light: 0x4F6B3C, dark: 0xA3C28B)
    case .graphite: Color(light: 0x5C5852, dark: 0xB3ADA3)
    }
  }

  var name: String { rawValue.capitalized }
}
