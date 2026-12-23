import SwiftUI
import Testing
import UIKit

@testable import Ormont

@MainActor
struct ThemeTests {
  /// WCAG's minimum for text, in light appearance, where brass on ivory is the closest call.
  @Test(arguments: [Theme.accent, Theme.negative, Theme.secondary])
  func textColoursStandOutFromTheBackground(color: Color) {
    #expect((luminance(Theme.background) + 0.05) / (luminance(color) + 0.05) >= 4.5)
  }

  @Test func theLabelOfASwipeActionStandsOut() {
    #expect(1.05 / (luminance(Theme.swipeAction) + 0.05) >= 4.5)
  }

  @Test func theAssetAccentIsTheSameBrass() throws {
    let asset = try #require(UIColor(named: "AccentColor"))

    #expect(luminance(Color(uiColor: asset)) == luminance(Theme.accent))
  }

  private func luminance(_ color: Color) -> Double {
    var light = EnvironmentValues()
    light.colorScheme = .light
    let parts = color.resolve(in: light)
    return 0.2126 * Double(parts.linearRed) + 0.7152 * Double(parts.linearGreen) + 0.0722 * Double(parts.linearBlue)
  }
}
