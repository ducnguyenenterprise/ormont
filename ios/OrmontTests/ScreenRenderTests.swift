import ComposableArchitecture
import SwiftUI
import Testing

@testable import Ormont

/// Pictures of the states a UI test cannot bring about. Skipped unless `SHOTS_DIR` is set.
private let shotsFolder = ProcessInfo.processInfo.environment["SHOTS_DIR"]

@MainActor
@Suite(.enabled(if: shotsFolder != nil, "Set TEST_RUNNER_SHOTS_DIR to capture screenshots."))
struct ScreenRenderTests {
  @Test(arguments: [
    ("30-list-loading", ExpensesFeature.LoadState.loading),
    ("31-list-load-failed", .failed("The database file could not be read.")),
  ])
  func rendersTheList(name: String, load: ExpensesFeature.LoadState) async throws {
    var state = withDependencies(Fixture.apply) { ExpensesFeature.State(account: Fixture.account) }
    state.load = load
    let store = Store(initialState: state) { EmptyReducer<ExpensesFeature.State, ExpensesFeature.Action>() }

    let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let environment = ProcessInfo.processInfo.environment
    let window = UIWindow(windowScene: scene)
    // The simulator may have been left on its side by an earlier run.
    let screen = scene.screen.bounds.size
    let (short, long) = (min(screen.width, screen.height), max(screen.width, screen.height))
    let isLandscape = environment["SHOTS_ORIENTATION"] == "landscape"
    window.frame = CGRect(x: 0, y: 0, width: isLandscape ? long : short, height: isLandscape ? short : long)
    window.overrideUserInterfaceStyle = environment["SHOTS_APPEARANCE"] == "dark" ? .dark : .light
    if let textSize = environment["SHOTS_TEXT_SIZE"] {
      window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(rawValue: textSize)
    }
    window.rootViewController = UIHostingController(
      rootView: NavigationStack {
        ExpenseListView(store: store, showsFilterButton: true, syncNotice: nil)
      }
      .tint(Theme.accent)
    )
    window.makeKeyAndVisible()
    try await Task.sleep(for: .seconds(1))

    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    let folder = URL(filePath: try #require(shotsFolder))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try #require(image.pngData()).write(to: folder.appending(path: "\(name).png"))
    window.isHidden = true
  }
}
