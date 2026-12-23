import ComposableArchitecture
import SwiftUI

struct AppView: View {
  let store: StoreOf<AppFeature>

  var body: some View {
    Group {
      switch store.state {
      case .launching:
        OrmontMark()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Theme.background.ignoresSafeArea())
      case .auth:
        if let auth = store.scope(state: \.auth, action: \.auth) {
          WelcomeView(store: auth)
        }
      case .main:
        if let main = store.scope(state: \.main, action: \.main) {
          MainView(store: main)
        }
      }
    }
    .tint(Theme.accent)
    .task { await store.send(.task).finish() }
  }
}
