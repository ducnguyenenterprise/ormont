import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

@MainActor
struct ExpensesFeatureTests {
  let expense = Fixture.expense(1)

  private func loadedState(_ expenses: [Expense]) -> ExpensesFeature.State {
    var state = withDependencies(Fixture.apply) { ExpensesFeature.State(account: Fixture.account) }
    state.library = Library(expenses: expenses)
    state.load = .loaded
    return state
  }

  @Test func showsTheLibraryAsItChanges() async {
    let library = Library(expenses: [expense])
    let store = TestStore(initialState: ExpensesFeature.State(account: Fixture.account)) {
      ExpensesFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.database.library = { _ in Fixture.stream(library) }
    }

    await store.send(.task)
    await store.receive(\.libraryLoaded) {
      $0.library = library
      $0.load = .loaded
    }
  }

  @Test func reportsALoadFailureAndRetries() async {
    struct Broken: LocalizedError { var errorDescription: String? { "The file is damaged." } }
    let isBroken = LockIsolated(true)
    let store = TestStore(initialState: ExpensesFeature.State(account: Fixture.account)) {
      ExpensesFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.database.library = { _ in
        isBroken.value
          ? AsyncThrowingStream { $0.finish(throwing: Broken()) }
          : Fixture.stream(Library())
      }
    }

    await store.send(.task)
    await store.receive(\.libraryFailed) { $0.load = .failed("The file is damaged.") }

    isBroken.setValue(false)
    await store.send(.retryButtonTapped) { $0.load = .loading }
    await store.receive(\.libraryLoaded) { $0.load = .loaded }
  }

  @Test func dropsFilteringOnADeletedCategory() async {
    var state = loadedState([])
    state.query.categoryIDs = [UUID(7), ExpenseCategory.food.id]
    state.selectedID = UUID(8)
    let store = TestStore(initialState: state) { ExpensesFeature() }

    await store.send(.libraryLoaded(Library())) {
      $0.query.categoryIDs = [ExpenseCategory.food.id]
      $0.selectedID = nil
    }
  }

  @Test func readsOutADeletionAndThatItCanBeUndone() async {
    let heard = LockIsolated<[String]>([])
    let store = TestStore(initialState: loadedState([expense])) {
      ExpensesFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.announce = { message in heard.withValue { $0.append(message) } }
      $0.continuousClock = ImmediateClock()
      $0.database.deleteExpense = { _, _ in }
    }

    await store.send(.deleteButtonTapped(expense.id)) { $0.deleted = expense }
    await store.receive(\.undoExpired) { $0.deleted = nil }
    await store.finish()

    #expect(heard.value == ["Deleted “Lunch”. Undo is available."])
  }

  @Test func offersUndoAfterDeleting() async {
    let calls = LockIsolated<[String]>([])
    var state = loadedState([expense])
    state.selectedID = expense.id
    let store = TestStore(initialState: state) {
      ExpensesFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.database.deleteExpense = { _, _ in calls.withValue { $0.append("delete") } }
      $0.database.restoreExpense = { _, _ in calls.withValue { $0.append("restore") } }
    }

    await store.send(.deleteButtonTapped(expense.id)) {
      $0.deleted = expense
      $0.selectedID = nil
    }
    await store.send(.undoButtonTapped) { $0.deleted = nil }
    await store.finish()
    #expect(calls.value.sorted() == ["delete", "restore"])
  }

  @Test func withdrawsTheUndoAfterAFewSeconds() async {
    let clock = TestClock()
    let store = TestStore(initialState: loadedState([expense])) {
      ExpensesFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.database.deleteExpense = { _, _ in }
    }

    await store.send(.deleteButtonTapped(expense.id)) { $0.deleted = expense }
    await clock.advance(by: ExpensesFeature.undoWindow)
    await store.receive(\.undoExpired) { $0.deleted = nil }
  }

  @Test func saysWhenADeleteCannotBeSaved() async {
    struct Full: LocalizedError { var errorDescription: String? { "The disk is full." } }
    let store = TestStore(initialState: loadedState([expense])) {
      ExpensesFeature()
    } withDependencies: {
      $0.continuousClock = TestClock()
      $0.database.deleteExpense = { _, _ in throw Full() }
    }

    await store.send(.deleteButtonTapped(expense.id)) { $0.deleted = expense }
    await store.receive(\.writeFailed) {
      $0.deleted = nil
      $0.failure = "The change could not be saved. The disk is full."
    }
  }

  @Test func opensTheFormToAddAndToEdit() async {
    let store = TestStore(initialState: loadedState([expense])) {
      ExpensesFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
    }

    await store.send(.addButtonTapped) {
      $0.destination = .form(
        ExpenseFormFeature.State(account: Fixture.account, categories: ExpenseCategory.presets)
      )
    }
    await store.send(.destination(.dismiss)) { $0.destination = nil }
    await store.send(.editButtonTapped(expense.id)) {
      $0.destination = .form(
        ExpenseFormFeature.State(account: Fixture.account, categories: ExpenseCategory.presets, editing: expense)
      )
    }
  }

  @Test func filtersAndClears() async {
    let store = TestStore(initialState: loadedState([expense])) { ExpensesFeature() }

    await store.send(.filterButtonTapped) { $0.isFilterPresented = true }
    await store.send(.categoryFilterToggled(ExpenseCategory.travel.id)) {
      $0.query.categoryIDs = [ExpenseCategory.travel.id]
    }
    #expect(withDependencies(Fixture.apply) { store.state.sections }.isEmpty)
    await store.send(.binding(.set(\.query.search, "train"))) { $0.query.search = "train" }
    await store.send(.clearFiltersButtonTapped) {
      $0.query.categoryIDs = []
      $0.query.search = ""
    }
    await store.send(.categoryFilterToggled(ExpenseCategory.food.id)) {
      $0.query.categoryIDs = [ExpenseCategory.food.id]
    }
    await store.send(.categoryFilterToggled(ExpenseCategory.food.id)) { $0.query.categoryIDs = [] }
  }

  @Test func opensCategoriesAndFollowsTheDate() async {
    let store = TestStore(initialState: loadedState([])) {
      ExpensesFeature()
    } withDependencies: {
      $0.calendar = Fixture.calendar
      $0.date.now = Fixture.now.addingTimeInterval(86_400)
    }

    await store.send(.manageCategoriesButtonTapped) {
      $0.destination = .categories(CategoriesFeature.State(accountID: Fixture.account.id))
    }
    await store.send(.dayChanged) { $0.today = Fixture.day(12, 24) }
  }
}
