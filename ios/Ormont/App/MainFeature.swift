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
    var signOutFailure: String?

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
  @Dependency(\.dayChanges) private var dayChanges

  var body: some ReducerOf<Self> {
    BindingReducer()
    Scope(state: \.expenses, action: \.expenses) { ExpensesFeature() }
    Scope(state: \.settings, action: \.settings) { SettingsFeature() }
    Reduce { state, action in
      switch action {
      case .task:
        return .merge(
          .send(.expenses(.task)),
          .send(.settings(.sync(.task))),
          .run { send in
            for await _ in dayChanges() {
              await send(.expenses(.dayChanged))
            }
          }
        )

      case .becameActive:
        return .merge(
          .send(.expenses(.dayChanged)),
          .send(.settings(.sync(.syncRequested)))
        )

      case .expenses(.refreshPulled):
        return .send(.settings(.sync(.syncRequested)))

      case .settingsButtonTapped:
        // Dismissed from its categories, the sheet would open on them again.
        state.settings.categories = nil
        state.isSettingsPresented = true
        return .none

      case .settings(.delegate(.signOut)):
        return signOut(state.account, prefill: nil)

      case .settings(.sync(.delegate(.signInAgain(let server)))):
        return signOut(state.account, prefill: SignInPrefill(email: state.account.email, server: server))

      case .signOutFinished(let prefill):
        return .send(.delegate(.signedOut(prefill: prefill)))

      case .signOutFailed(let error):
        state.signOutFailure = error.localizedDescription
        state.isSettingsPresented = false
        return .none

      case .binding, .expenses, .settings, .delegate:
        return .none
      }
    }
  }

  private func signOut(_ account: Account, prefill: SignInPrefill?) -> Effect<Action> {
    .concatenate(
      .send(.settings(.sync(.stopped))),
      .run { send in
        try await accounts.signOut(account)
        await send(.signOutFinished(prefill: prefill))
      } catch: { error, send in
        await send(.signOutFailed(error))
      }
    )
  }
}

private enum DayChangesKey: DependencyKey {
  /// Yields at every midnight that passes while the app is open.
  static let liveValue: @Sendable () -> AsyncStream<Void> = {
    AsyncStream { continuation in
      let task = Task {
        for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in }) {
          continuation.yield()
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }
  static let testValue: @Sendable () -> AsyncStream<Void> = { .finished }
}

extension DependencyValues {
  var dayChanges: @Sendable () -> AsyncStream<Void> {
    get { self[DayChangesKey.self] }
    set { self[DayChangesKey.self] = newValue }
  }
}
