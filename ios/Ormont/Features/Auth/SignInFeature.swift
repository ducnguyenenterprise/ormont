import ComposableArchitecture
import Foundation

@Reducer
struct SignInFeature {
  /// In the order the form shows them.
  enum Field: CaseIterable {
    case email, password, server
  }

  @ObservableState
  struct State: Equatable {
    var email = ""
    var password = ""
    var server = ""
    var isServerShown = false
    var messages: [Field: String] = [:]
    var isWorking = false
    var failure: String?
    @Presents var alert: AlertState<Action.Alert>?

    /// Filled in when a person arrives from sync to sign in to the account that is already on the server.
    init(email: String = "", server: URL? = nil) {
      @Dependency(\.defaultServer) var defaultServer
      self.email = email
      self.server = (server ?? defaultServer)?.absoluteString ?? ""
      isServerShown = server != nil
    }
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case submitButtonTapped
    case response(Result<Account, any Error>)
    case alert(PresentationAction<Alert>)
    case delegate(Delegate)

    enum Alert {
      case replaceLocalAccount
    }

    @CasePathable
    enum Delegate {
      case signedIn(Account)
    }
  }

  @Dependency(\.accounts) private var accounts

  var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding:
        state.failure = nil
        state.messages = [:]
        return .none

      case .submitButtonTapped:
        guard !state.isWorking else { return .none }
        state.failure = nil
        state.messages = Self.messages(for: state)
        guard state.messages.isEmpty else { return .announce(state.messages.firstInvalid?.message) }
        return signIn(&state, replacingLocal: false)

      case .alert(.presented(.replaceLocalAccount)):
        return signIn(&state, replacingLocal: true)

      case .response(.success(let account)):
        state.isWorking = false
        return .send(.delegate(.signedIn(account)))

      case .response(.failure(let error)):
        state.isWorking = false
        if error as? AccountError == .localAccountDiffers {
          state.alert = .replaceLocalAccount
        } else {
          state.failure = Self.explain(error)
        }
        // The alert reads itself out.
        return .announce(state.failure)

      case .alert, .delegate:
        return .none
      }
    }
    .ifLet(\.$alert, action: \.alert)
  }

  private func signIn(_ state: inout State, replacingLocal: Bool) -> Effect<Action> {
    state.isWorking = true
    let email = AccountForm.normalizedEmail(state.email)
    let server = state.isServerShown ? AccountForm.serverURL(state.server) : nil
    return .run { [password = state.password] send in
      await send(.response(Result { try await accounts.signIn(email, password, server, replacingLocal) }))
    }
  }

  private static func messages(for state: State) -> [Field: String] {
    var messages: [Field: String] = [:]
    messages[.email] = AccountForm.emailMessage(AccountForm.normalizedEmail(state.email))
    if state.password.isEmpty {
      messages[.password] = "Enter your password."
    }
    if state.isServerShown && AccountForm.serverURL(state.server) == nil {
      messages[.server] = "Enter the server address, like http://127.0.0.1:8080."
    }
    return messages
  }

  private static func explain(_ error: any Error) -> String {
    switch error {
    case AccountError.unknownEmail:
      "There is no account for this email on this device. To bring one from a server, turn on “Sync from a server”."
    case AccountError.wrongPassword:
      "The email or password is not right."
    case SyncError.unreachable:
      "The server could not be reached. Check the address and your connection."
    case SyncError.rejected(let message):
      message
    default:
      "Sign in failed. \(error.localizedDescription)"
    }
  }
}

extension AlertState where Action == SignInFeature.Action.Alert {
  static let replaceLocalAccount = Self {
    TextState("Replace the account on this device?")
  } actions: {
    ButtonState(role: .destructive, action: .replaceLocalAccount) {
      TextState("Remove and Sign In")
    }
    ButtonState(role: .cancel) {
      TextState("Cancel")
    }
  } message: {
    TextState(
      "This device has a different Ormont account for this email. Signing in to the server account removes the one here and everything in it."
    )
  }
}
