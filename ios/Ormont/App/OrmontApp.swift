import ComposableArchitecture
import SwiftUI

@main
struct OrmontApp: App {
  private let store: StoreOf<AppFeature>
  private let calendar: Calendar

  init() {
    let options = LaunchOptions(arguments: ProcessInfo.processInfo.arguments)
    prepareDependencies { options.apply(to: &$0) }
    store = Store(initialState: .launching) { AppFeature() }
    @Dependency(\.calendar) var calendar
    self.calendar = calendar
    Theme.applyNavigationTitleFonts()
  }

  var body: some Scene {
    WindowGroup {
      // Unit tests run inside the app; an idle app keeps them isolated from it.
      if isTesting {
        EmptyView()
      } else {
        AppView(store: store)
          .environment(\.calendar, calendar)
      }
    }
  }
}
