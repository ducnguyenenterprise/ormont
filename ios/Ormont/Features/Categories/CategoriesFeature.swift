import ComposableArchitecture

/// The categories a person has made, next to the presets.
@Reducer
struct CategoriesFeature {
  @ObservableState
  struct State: Equatable {
    let accountID: Account.ID
    var library = Library()
    var failure: String?
    @Presents var form: CategoryFormFeature.State?
    @Presents var alert: AlertState<Action.Alert>?

    func expenseCount(in category: ExpenseCategory.ID) -> Int {
      library.expenses.count { $0.categoryID == category }
    }
  }

  enum Action {
    case task
    case libraryLoaded(Library)
    case addButtonTapped
    case categoryTapped(ExpenseCategory)
    case deleteButtonTapped(ExpenseCategory)
    case failed(any Error)
    case form(PresentationAction<CategoryFormFeature.Action>)
    case alert(PresentationAction<Alert>)

    enum Alert: Equatable {
      case confirmDelete(ExpenseCategory.ID)
    }
  }

  @Dependency(\.database) private var database

  var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .task:
        return .run { [account = state.accountID] send in
          for try await library in database.library(account) {
            await send(.libraryLoaded(library), animation: .default)
          }
        } catch: { error, send in
          await send(.failed(error))
        }

      case .libraryLoaded(let library):
        state.library = library
        return .none

      case .addButtonTapped:
        state.form = CategoryFormFeature.State(accountID: state.accountID, others: state.library.customCategories)
        return .none

      case .categoryTapped(let category):
        state.form = CategoryFormFeature.State(
          accountID: state.accountID,
          others: state.library.customCategories.filter { $0.id != category.id },
          editing: category
        )
        return .none

      case .deleteButtonTapped(let category):
        let count = state.expenseCount(in: category.id)
        guard count > 0 else { return delete(category.id, account: state.accountID) }
        state.alert = .confirmDelete(category, expenseCount: count)
        return .none

      case .alert(.presented(.confirmDelete(let id))):
        return delete(id, account: state.accountID)

      case .failed(let error):
        state.failure = "The category could not be changed. \(error.localizedDescription)"
        return .none

      case .form, .alert:
        return .none
      }
    }
    .ifLet(\.$form, action: \.form) { CategoryFormFeature() }
    .ifLet(\.$alert, action: \.alert)
  }

  private func delete(_ id: ExpenseCategory.ID, account: Account.ID) -> Effect<Action> {
    .run { send in
      do {
        try await database.deleteCategory(id, account)
      } catch {
        await send(.failed(error))
      }
    }
  }
}

extension AlertState where Action == CategoriesFeature.Action.Alert {
  static func confirmDelete(_ category: ExpenseCategory, expenseCount: Int) -> Self {
    Self {
      TextState("Delete “\(category.name)”?")
    } actions: {
      ButtonState(role: .destructive, action: .confirmDelete(category.id)) {
        TextState("Delete")
      }
      ButtonState(role: .cancel) {
        TextState("Cancel")
      }
    } message: {
      TextState(
        expenseCount == 1
          ? "Its 1 expense moves to Other."
          : "Its \(expenseCount) expenses move to Other."
      )
    }
  }
}
