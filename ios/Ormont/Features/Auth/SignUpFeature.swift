import ComposableArchitecture

@Reducer
struct SignUpFeature {
  /// In the order the form shows them.
  enum Field: CaseIterable {
    case email, password, confirmation
  }

  @ObservableState
  struct State: Equatable {
    var email = ""
    var password = ""
    var confirmation = ""
    var currency = Currency.usd
    var messages: [Field: String] = [:]
    var isWorking = false
    var failure: String?
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case submitButtonTapped
    case response(Result<Account, any Error>)
    case delegate(Delegate)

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
        // After a first attempt the messages follow what is being typed.
        if !state.messages.isEmpty { state.messages = Self.messages(for: state) }
        return .none

      case .submitButtonTapped:
        guard !state.isWorking else { return .none }
        state.failure = nil
        state.messages = Self.messages(for: state)
        guard state.messages.isEmpty else { return .announce(state.messages.firstInvalid?.message) }
        state.isWorking = true
        let email = AccountForm.normalizedEmail(state.email)
        return .run { [password = state.password, currency = state.currency] send in
          await send(.response(Result { try await accounts.signUp(email, password, currency) }))
        }

      case .response(.success(let account)):
        state.isWorking = false
        return .send(.delegate(.signedIn(account)))

      case .response(.failure(let error)):
        state.isWorking = false
        if error as? AccountError == .emailInUse {
          state.messages[.email] = "This device already has an account for this email. Sign in instead."
        } else {
          state.failure = "The account could not be created. \(error.localizedDescription)"
        }
        return .announce(state.messages[.email] ?? state.failure)

      case .delegate:
        return .none
      }
    }
  }

  private static func messages(for state: State) -> [Field: String] {
    var messages: [Field: String] = [:]
    messages[.email] = AccountForm.emailMessage(AccountForm.normalizedEmail(state.email))
    messages[.password] = AccountForm.passwordMessage(state.password)
    if state.confirmation != state.password {
      messages[.confirmation] = "The passwords do not match."
    }
    return messages
  }
}
