import ComposableArchitecture

@Reducer
struct SettingsFeature {
  @ObservableState
  struct State: Equatable {
    let account: Account
    var sync: SyncFeature.State
    @Presents var categories: CategoriesFeature.State?

    init(account: Account) {
      self.account = account
      sync = SyncFeature.State(account: account)
    }
  }

  enum Action {
    case sync(SyncFeature.Action)
    case categories(PresentationAction<CategoriesFeature.Action>)
    case categoriesButtonTapped
    case signOutButtonTapped
    case delegate(Delegate)

    @CasePathable
    enum Delegate {
      case signOut
    }
  }

  var body: some ReducerOf<Self> {
    Scope(state: \.sync, action: \.sync) { SyncFeature() }
    Reduce { state, action in
      switch action {
      case .categoriesButtonTapped:
        state.categories = CategoriesFeature.State(accountID: state.account.id)
        return .none

      case .signOutButtonTapped:
        return .send(.delegate(.signOut))

      case .sync, .categories, .delegate:
        return .none
      }
    }
    .ifLet(\.$categories, action: \.categories) { CategoriesFeature() }
  }
}
