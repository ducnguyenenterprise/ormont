import ComposableArchitecture
import Foundation
import GRDB

/// The launch arguments that tests and screen captures use.
struct LaunchOptions: Equatable {
  /// `-ui-testing`: nothing is read from or written to the device.
  var isUITesting: Bool
  /// `-sample-data`: opens the sample account at once.
  var opensSample: Bool
  /// `-server-url <url>`: pre-fills the server address.
  var server: URL?

  init(arguments: [String]) {
    isUITesting = arguments.contains("-ui-testing")
    opensSample = arguments.contains("-sample-data")
    server = arguments.firstIndex(of: "-server-url")
      .flatMap { arguments.indices.contains($0 + 1) ? AccountForm.serverURL(arguments[$0 + 1]) : nil }
  }

  func apply(to dependencies: inout DependencyValues) {
    dependencies.calendar = .gregorian(matching: dependencies.calendar)
    dependencies.launchesIntoSample = opensSample
    dependencies.defaultServer = server
    if isUITesting {
      dependencies.database = .grdb { try DatabaseQueue() }
      dependencies.keychain = .inMemory()
    }
  }
}

private enum DefaultServerKey: DependencyKey {
  static let liveValue: URL? = nil
  static let testValue: URL? = nil
}

private enum LaunchesIntoSampleKey: DependencyKey {
  static let liveValue = false
  static let testValue = false
}

extension DependencyValues {
  var defaultServer: URL? {
    get { self[DefaultServerKey.self] }
    set { self[DefaultServerKey.self] = newValue }
  }

  var launchesIntoSample: Bool {
    get { self[LaunchesIntoSampleKey.self] }
    set { self[LaunchesIntoSampleKey.self] = newValue }
  }
}
