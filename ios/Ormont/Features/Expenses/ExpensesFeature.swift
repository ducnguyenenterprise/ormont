import ComposableArchitecture
import Foundation

/// The list of expenses and everything done from it: search, filter, sort, add, edit, delete and undo.
@Reducer
struct ExpensesFeature {
  static let undoWindow = Duration.seconds(8)

  @Reducer
  enum Destination {
    case form(ExpenseFormFeature)
    case categories(CategoriesFeature)
  }

  enum LoadState: Equatable {
    case loading
    case loaded
    case failed(String)
  }

  @ObservableState
  struct State: Equatable {
    let account: Account
    var library = Library()
    var load = LoadState.loading
    var query: ExpenseQuery
    var today: Day
    var selectedID: Expense.ID?
    /// The last deleted expense, while it can still be brought back.
    var deleted: Expense?
    var isFilterPresented = false
    var failure: String?
    @Presents var destination: Destination.State?

    init(account: Account) {
      @Dependency(\.calendar) var calendar
      @Dependency(\.date.now) var now
      self.account = account
      let today = Day(now, calendar: calendar)
      self.today = today
      query = ExpenseQuery(today: today, calendar: calendar)
    }

    var sections: [ExpenseSection] {
      @Dependency(\.calendar) var calendar
      return query.sections(from: library.expenses, today: today, calendar: calendar)
    }

    var summary: MonthSummary {
      MonthSummary(expenses: library.expenses, month: today)
    }
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case task
    case libraryLoaded(Library)
    case libraryFailed(any Error)
    case retryButtonTapped
    case dayChanged
    case refreshPulled
    case addButtonTapped
    case editButtonTapped(Expense.ID)
    case deleteButtonTapped(Expense.ID)
    case undoButtonTapped
    case undoExpired
    case writeFailed(any Error)
    case filterButtonTapped
    case categoryFilterToggled(ExpenseCategory.ID)
    case clearFiltersButtonTapped
    case manageCategoriesButtonTapped
    case destination(PresentationAction<Destination.Action>)
  }

  private enum Cancel {
    case library, undo
  }

  @Dependency(\.calendar) private var calendar
  @Dependency(\.continuousClock) private var clock
  @Dependency(\.database) private var database
  @Dependency(\.date.now) private var now

  var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .task:
        return observeLibrary(state.account.id)

      case .retryButtonTapped:
        state.load = .loading
        return observeLibrary(state.account.id)

      case .libraryLoaded(let library):
        state.library = library
        state.load = .loaded
        // A category filtered on may have been deleted, here or on another device.
        state.query.categoryIDs.formIntersection(library.categories.map(\.id))
        if !library.expenses.contains(where: { $0.id == state.selectedID }) { state.selectedID = nil }
        return .none

      case .libraryFailed(let error):
        state.load = .failed(error.localizedDescription)
        return .none

      case .dayChanged:
        state.today = Day(now, calendar: calendar)
        return .none

      case .addButtonTapped:
        state.destination = .form(
          ExpenseFormFeature.State(account: state.account, categories: state.library.categories)
        )
        return .none

      case .editButtonTapped(let id):
        guard let expense = state.library.expenses.first(where: { $0.id == id }) else { return .none }
        state.destination = .form(
          ExpenseFormFeature.State(account: state.account, categories: state.library.categories, editing: expense)
        )
        return .none

      case .deleteButtonTapped(let id):
        guard let expense = state.library.expenses.first(where: { $0.id == id }) else { return .none }
        state.deleted = expense
        if state.selectedID == id { state.selectedID = nil }
        return .merge(
          .announce("Deleted “\(expense.title)”. Undo is available."),
          .run { [account = state.account.id] send in
            do {
              try await database.deleteExpense(id, account)
            } catch {
              await send(.writeFailed(error))
            }
          },
          .run { send in
            try await clock.sleep(for: Self.undoWindow)
            await send(.undoExpired, animation: .default)
          }
          .cancellable(id: Cancel.undo, cancelInFlight: true)
        )

      case .undoButtonTapped:
        guard let expense = state.deleted else { return .none }
        state.deleted = nil
        return .merge(
          .cancel(id: Cancel.undo),
          .run { [account = state.account.id] send in
            do {
              try await database.restoreExpense(expense.id, account)
            } catch {
              await send(.writeFailed(error))
            }
          }
        )

      case .undoExpired:
        state.deleted = nil
        return .none

      case .writeFailed(let error):
        state.deleted = nil
        state.failure = "The change could not be saved. \(error.localizedDescription)"
        return .cancel(id: Cancel.undo)

      case .filterButtonTapped:
        state.isFilterPresented = true
        return .none

      case .categoryFilterToggled(let id):
        state.query.categoryIDs.formSymmetricDifference([id])
        return .none

      case .clearFiltersButtonTapped:
        state.query.clearFilters()
        state.query.search = ""
        return .none

      case .manageCategoriesButtonTapped:
        state.destination = .categories(CategoriesFeature.State(accountID: state.account.id))
        return .none

      case .binding, .destination, .refreshPulled:
        return .none
      }
    }
    .ifLet(\.$destination, action: \.destination)
  }

  private func observeLibrary(_ account: Account.ID) -> Effect<Action> {
    .run { send in
      for try await library in database.library(account) {
        await send(.libraryLoaded(library), animation: .default)
      }
    } catch: { error, send in
      await send(.libraryFailed(error))
    }
    .cancellable(id: Cancel.library, cancelInFlight: true)
  }
}

extension ExpensesFeature.Destination.State: Equatable {}
