import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

@MainActor
struct CategoriesFeatureTests {
  let coffee = ExpenseCategory(id: UUID(1), name: "Coffee", symbol: "cup.and.saucer.fill", color: .brass)

  private func state(expenses: [Expense] = []) -> CategoriesFeature.State {
    var state = CategoriesFeature.State(accountID: Fixture.account.id)
    state.library = Library(expenses: expenses, customCategories: [coffee])
    return state
  }

  @Test func showsTheCategories() async {
    let library = Library(customCategories: [coffee])
    let store = TestStore(initialState: CategoriesFeature.State(accountID: Fixture.account.id)) {
      CategoriesFeature()
    } withDependencies: {
      $0.database.library = { _ in Fixture.stream(library) }
    }

    await store.send(.task)
    await store.receive(\.libraryLoaded) { $0.library = library }
  }

  @Test func asksWithTheCountBeforeDeletingOneInUse() async {
    let deleted = LockIsolated<ExpenseCategory.ID?>(nil)
    let expenses = [Fixture.expense(2, category: coffee), Fixture.expense(3, category: coffee)]
    let store = TestStore(initialState: state(expenses: expenses)) {
      CategoriesFeature()
    } withDependencies: {
      $0.database.deleteCategory = { id, _ in deleted.setValue(id) }
    }

    await store.send(.deleteButtonTapped(coffee)) {
      $0.alert = .confirmDelete(coffee, expenseCount: 2)
    }
    #expect(deleted.value == nil)
    await store.send(.alert(.presented(.confirmDelete(coffee.id)))) { $0.alert = nil }
    await store.finish()
    #expect(deleted.value == coffee.id)
  }

  @Test func deletesAnUnusedOneAtOnce() async {
    let deleted = LockIsolated<ExpenseCategory.ID?>(nil)
    let store = TestStore(initialState: state()) {
      CategoriesFeature()
    } withDependencies: {
      $0.database.deleteCategory = { id, _ in deleted.setValue(id) }
    }

    await store.send(.deleteButtonTapped(coffee))
    await store.finish()
    #expect(deleted.value == coffee.id)
  }

  @Test func opensTheFormToAddAndToEdit() async {
    let store = TestStore(initialState: state()) {
      CategoriesFeature()
    } withDependencies: {
      $0.uuid = .constant(UUID(99))
    }

    await store.send(.addButtonTapped) {
      $0.form = CategoryFormFeature.State(accountID: Fixture.account.id, others: [coffee])
    }
    await store.send(.form(.dismiss)) { $0.form = nil }
    await store.send(.categoryTapped(coffee)) {
      $0.form = CategoryFormFeature.State(accountID: Fixture.account.id, others: [], editing: coffee)
    }
  }
}

@MainActor
struct CategoryFormFeatureTests {
  @Test func refusesATakenNameAndFollowsTheFix() async {
    let store = TestStore(
      initialState: withDependencies {
        $0.uuid = .constant(UUID(99))
      } operation: {
        CategoryFormFeature.State(accountID: Fixture.account.id, others: [])
      }
    ) {
      CategoryFormFeature()
    }

    await store.send(\.binding.name, "food") { $0.name = "food" }
    await store.send(.saveButtonTapped) { $0.message = "You already have a category called food." }
    await store.send(\.binding.name, "Books") {
      $0.name = "Books"
      $0.message = nil
    }
  }

  @Test func savesAndCloses() async {
    let saved = LockIsolated<ExpenseCategory?>(nil)
    let isDismissed = LockIsolated(false)
    let store = TestStore(
      initialState: withDependencies {
        $0.uuid = .constant(UUID(99))
      } operation: {
        CategoryFormFeature.State(accountID: Fixture.account.id, others: [])
      }
    ) {
      CategoryFormFeature()
    } withDependencies: {
      $0.database.saveCategory = { category, _ in saved.setValue(category) }
      $0.dismiss = DismissEffect { isDismissed.setValue(true) }
    }

    await store.send(\.binding.name, " Books ") { $0.name = " Books " }
    await store.send(\.binding.color, .teal) { $0.color = .teal }
    await store.send(.saveButtonTapped)
    await store.finish()

    #expect(saved.value == ExpenseCategory(id: UUID(99), name: "Books", symbol: "tag.fill", color: .teal))
    #expect(isDismissed.value)
  }
}
