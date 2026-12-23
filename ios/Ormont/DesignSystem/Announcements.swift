import ComposableArchitecture
import SwiftUI

/// VoiceOver does not notice text that appears, so what a person must hear is read out.
private enum AnnounceKey: DependencyKey {
  static let liveValue: @Sendable (String) async -> Void = { message in
    await MainActor.run {
      var text = AttributedString(message)
      // Or the reading of whatever takes focus next cuts it off.
      text.accessibilitySpeechAnnouncementPriority = .high
      AccessibilityNotification.Announcement(text).post()
    }
  }
  static let testValue: @Sendable (String) async -> Void = { _ in }
}

extension DependencyValues {
  var announce: @Sendable (String) async -> Void {
    get { self[AnnounceKey.self] }
    set { self[AnnounceKey.self] = newValue }
  }
}

extension Effect {
  static func announce(_ message: String?) -> Self {
    guard let message else { return .none }
    return .run { _ in
      @Dependency(\.announce) var announce
      await announce(message)
    }
  }
}

extension Dictionary where Key: CaseIterable {
  /// The first field a form refused, in the order of its cases.
  var firstInvalid: (field: Key, message: Value)? {
    Key.allCases.lazy.compactMap { field in self[field].map { (field, $0) } }.first
  }
}
