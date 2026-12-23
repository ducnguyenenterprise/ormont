import ComposableArchitecture

/// The signed-out side of the app: the welcome screen and the ways in.
@Reducer
struct AuthFeature {
  @Reducer
  enum Destination {
    case signIn(SignInFeature)
    case signUp(SignUpFeature)
  }

  @ObservableState
  struct State: Equatable {
    @Presents var destination: Destination.State?
    var isStartingSample = false
    var failure: String?
  }

  enum Action {
    case createAccountButtonTapped
    case signInButtonTapped
    case exploreSampleButtonTapped
    case sampleResponse(Result<Account, any Error>)
    case destination(PresentationAction<Destination.Action>)
    case delegate(Delegate)

    @CasePathable
    enum Delegate {
      case signedIn(Account)
    }
  }

  @Dependency(\.accounts) private var accounts

  var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .createAccountButtonTapped:
        state.destination = .signUp(SignUpFeature.State())
        return .none

      case .signInButtonTapped:
        state.destination = .signIn(SignInFeature.State())
        return .none

      case .exploreSampleButtonTapped:
        state.isStartingSample = true
        state.failure = nil
        return .run { send in
          await send(.sampleResponse(Result { try await accounts.startSample() }))
        }

      case .sampleResponse(.success(let account)):
        state.isStartingSample = false
        return .send(.delegate(.signedIn(account)))

      case .sampleResponse(.failure(let error)):
        state.isStartingSample = false
        state.failure = "The sample could not be opened. \(error.localizedDescription)"
        return .none

      case .destination(.presented(.signUp(.delegate(.signedIn(let account))))),
        .destination(.presented(.signIn(.delegate(.signedIn(let account))))):
        return .send(.delegate(.signedIn(account)))

      case .destination, .delegate:
        return .none
      }
    }
    .ifLet(\.$destination, action: \.destination)
  }
}

extension AuthFeature.Destination.State: Equatable {}
