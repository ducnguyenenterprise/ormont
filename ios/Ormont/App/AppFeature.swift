import ComposableArchitecture

/// Decides which side of the app is on screen: signed out or signed in.
@Reducer
struct AppFeature {
  @ObservableState
  enum State: Equatable {
    case launching
    case auth(AuthFeature.State)
    case main(MainFeature.State)
  }

  enum Action {
    case task
    case restored(Account?)
    case auth(AuthFeature.Action)
    case main(MainFeature.Action)
  }

  @Dependency(\.accounts) private var accounts
  @Dependency(\.launchesIntoSample) private var launchesIntoSample

  var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .task:
        guard state == .launching else { return .none }
        return .run { send in
          // A session that cannot be read back means signing in again.
          let account =
            try? await launchesIntoSample ? accounts.startSample() : accounts.restore()
          await send(.restored(account))
        }

      case .restored(let account?):
        state = .main(MainFeature.State(account: account))
        return .none

      case .restored(nil):
        state = .auth(AuthFeature.State())
        return .none

      case .auth(.delegate(.signedIn(let account))):
        state = .main(MainFeature.State(account: account))
        return .none

      case .main(.delegate(.signedOut(let prefill))):
        var auth = AuthFeature.State()
        if let prefill {
          auth.destination = .signIn(SignInFeature.State(email: prefill.email, server: prefill.server))
        }
        state = .auth(auth)
        return .none

      case .auth, .main:
        return .none
      }
    }
    .ifCaseLet(\.auth, action: \.auth) { AuthFeature() }
    .ifCaseLet(\.main, action: \.main) { MainFeature() }
  }
}
