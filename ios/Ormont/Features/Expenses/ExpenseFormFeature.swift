import ComposableArchitecture
import Foundation

/// Adds an expense, or edits one.
@Reducer
struct ExpenseFormFeature {
  @ObservableState
  struct State: Equatable {
    let account: Account
    let categories: [ExpenseCategory]
    let original: Expense?
    let expenseID: Expense.ID
    var draft: ExpenseDraft
    var messages: [ExpenseDraft.Field: String] = [:]
    var isSaving = false
    var failure: String?
    var isLocating = false
    /// What the location field held when the search began.
    var placeBeforeLocating = ""
    var locationProblem: LocationError?

    init(account: Account, categories: [ExpenseCategory], editing original: Expense? = nil) {
      @Dependency(\.calendar) var calendar
      @Dependency(\.date.now) var now
      @Dependency(\.locale) var locale
      @Dependency(\.uuid) var uuid
      self.account = account
      self.categories = categories
      self.original = original
      expenseID = original?.id ?? uuid()
      guard let original else {
        draft = ExpenseDraft(date: now)
        return
      }
      draft = ExpenseDraft(
        title: original.title,
        amountText: Money.editingText(original.amountMinor, currency: account.currency, locale: locale),
        date: original.day.date(in: calendar),
        categoryID: categories.category(for: original.categoryID).id,
        location: original.location ?? "",
        notes: original.notes ?? ""
      )
    }
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case saveButtonTapped
    case cancelButtonTapped
    case saveFailed(any Error)
    case useCurrentLocationButtonTapped
    case locationResponse(Result<String, any Error>)
  }

  @Dependency(\.calendar) private var calendar
  @Dependency(\.database) private var database
  @Dependency(\.date.now) private var now
  @Dependency(\.dismiss) private var dismiss
  @Dependency(\.locale) private var locale
  @Dependency(\.location) private var location

  var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding:
        state.failure = nil
        // After a first attempt the messages follow what is being typed.
        if !state.messages.isEmpty {
          do throws(ExpenseDraft.Invalid) {
            _ = try expense(from: state)
            state.messages = [:]
          } catch {
            state.messages = error.messages
          }
        }
        return .none

      case .saveButtonTapped:
        guard !state.isSaving else { return .none }
        state.failure = nil
        let saved: Expense
        do throws(ExpenseDraft.Invalid) {
          saved = try expense(from: state)
        } catch {
          state.messages = error.messages
          return .announce(error.messages.firstInvalid?.message)
        }
        state.messages = [:]
        state.isSaving = true
        return .run { [account = state.account.id] send in
          do {
            try await database.saveExpense(saved, account)
            await dismiss()
          } catch {
            await send(.saveFailed(error))
          }
        }

      case .cancelButtonTapped:
        return .run { _ in await dismiss() }

      case .saveFailed(let error):
        state.isSaving = false
        state.failure = "The expense could not be saved. \(error.localizedDescription)"
        return .announce(state.failure)

      case .useCurrentLocationButtonTapped:
        state.isLocating = true
        state.locationProblem = nil
        state.placeBeforeLocating = state.draft.location
        return .run { send in
          await send(.locationResponse(Result { try await location.currentPlace() }))
        }

      case .locationResponse(.success(let place)):
        state.isLocating = false
        // A place typed while the search ran is what the person meant.
        guard state.draft.location == state.placeBeforeLocating else { return .none }
        state.draft.location = String(place.prefix(ExpenseDraft.locationLimit))
        return .none

      case .locationResponse(.failure(let error)):
        state.isLocating = false
        state.locationProblem = error as? LocationError ?? .unavailable
        return .none
      }
    }
  }

  private func expense(from state: State) throws(ExpenseDraft.Invalid) -> Expense {
    try state.draft.expense(
      id: state.expenseID,
      createdAt: state.original?.createdAt ?? now,
      currency: state.account.currency,
      locale: locale,
      now: now,
      calendar: calendar
    )
  }
}
