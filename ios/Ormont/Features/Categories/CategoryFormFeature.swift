import ComposableArchitecture
import Foundation

/// Creates a category, or renames and restyles one.
@Reducer
struct CategoryFormFeature {
  @ObservableState
  struct State: Equatable {
    let accountID: Account.ID
    let categoryID: ExpenseCategory.ID
    let others: [ExpenseCategory]
    let isNew: Bool
    var name: String
    var symbol: String
    var color: CategoryColor
    var message: String?
    var failure: String?

    init(accountID: Account.ID, others: [ExpenseCategory], editing category: ExpenseCategory? = nil) {
      @Dependency(\.uuid) var uuid
      self.accountID = accountID
      self.others = others
      isNew = category == nil
      categoryID = category?.id ?? uuid()
      name = category?.name ?? ""
      symbol = category?.symbol ?? ExpenseCategory.symbolChoices[0].symbol
      color = category?.color ?? .brass
    }
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case saveButtonTapped
    case cancelButtonTapped
    case saveFailed(any Error)
  }

  @Dependency(\.database) private var database
  @Dependency(\.dismiss) private var dismiss

  var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding(\.name):
        if state.message != nil {
          state.message = ExpenseCategory.nameMessage(state.name, others: state.others)
        }
        return .none

      case .binding:
        return .none

      case .saveButtonTapped:
        state.failure = nil
        state.message = ExpenseCategory.nameMessage(state.name, others: state.others)
        guard state.message == nil else { return .none }
        let category = ExpenseCategory(
          id: state.categoryID,
          name: state.name.trimmingCharacters(in: .whitespacesAndNewlines),
          symbol: state.symbol,
          color: state.color
        )
        return .run { [account = state.accountID] send in
          do {
            try await database.saveCategory(category, account)
            await dismiss()
          } catch {
            await send(.saveFailed(error))
          }
        }

      case .cancelButtonTapped:
        return .run { _ in await dismiss() }

      case .saveFailed(let error):
        state.failure = "The category could not be saved. \(error.localizedDescription)"
        return .none
      }
    }
  }
}
