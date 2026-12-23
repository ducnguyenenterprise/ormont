import ComposableArchitecture
import Foundation

/// The signed-in app: the expense list and settings, and the moments at which to sync.
@Reducer
struct MainFeature {
  @ObservableState
  struct State: Equatable {
    let account: Account
    var expenses: ExpensesFeature.State
    var settings: SettingsFeature.State
    var isSettingsPresented = false

    init(account: Account) {
      self.account = account
      expenses = ExpensesFeature.State(account: account)
      settings = SettingsFeature.State(account: account)
    }
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case task
    case becameActive
    case settingsButtonTapped
    case expenses(ExpensesFeature.Action)
    case settings(SettingsFeature.Action)
    case signOutFinished(prefill: SignInPrefill?)
    case signOutFailed(any Error)
    case delegate(Delegate)

    @CasePathable
    enum Delegate {
      case signedOut(prefill: SignInPrefill?)
    }
  }

  /// Takes a person from sync straight to signing in to the account already on the server.
  struct SignInPrefill: Equatable, Sendable {
    var email: String
    var server: URL?
  }

  @Dependency(\.accounts) private var accounts

  var body: some ReducerOf<Self> {
    BindingReducer()
    Scope(state: \.expenses, action: \.expenses) { ExpensesFeature() }
    Scope(state: \.settings, action: \.settings) { SettingsFeature() }
    Reduce { state, action in
      switch action {
      case .task:
        return .merge(
          .send(.expenses(.task)),
          .send(.settings(.sync(.task)))
        )

      case .becameActive:
        return .merge(
          .send(.expenses(.dayChanged)),
          .send(.settings(.sync(.syncRequested)))
        )

      case .expenses(.refreshPulled):
        return .send(.settings(.sync(.syncRequested)))

      case .settingsButtonTapped:
        state.isSettingsPresented = true
        return .none

      case .settings(.delegate(.signOut)):
        return signOut(state.account, prefill: nil)

      case .settings(.sync(.delegate(.signInAgain(let server)))):
        return signOut(state.account, prefill: SignInPrefill(email: state.account.email, server: server))

      case .signOutFinished(let prefill):
        return .send(.delegate(.signedOut(prefill: prefill)))

      case .signOutFailed(let error):
        state.expenses.failure = "Sign out failed. \(error.localizedDescription)"
        state.isSettingsPresented = false
        return .none

      case .binding, .expenses, .settings, .delegate:
        return .none
      }
    }
  }

  private func signOut(_ account: Account, prefill: SignInPrefill?) -> Effect<Action> {
    .run { send in
      try await accounts.signOut(account)
      await send(.signOutFinished(prefill: prefill))
    } catch: { error, send in
      await send(.signOutFailed(error))
    }
  }
}
