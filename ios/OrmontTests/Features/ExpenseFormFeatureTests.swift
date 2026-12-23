import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

@MainActor
struct ExpenseFormFeatureTests {
  private func makeStore(
    editing expense: Expense? = nil,
    dependencies: @escaping (inout DependencyValues) -> Void = { _ in }
  ) -> TestStoreOf<ExpenseFormFeature> {
    TestStore(
      initialState: ExpenseFormFeature.State(
        account: Fixture.account,
        categories: ExpenseCategory.presets,
        editing: expense
      )
    ) {
      ExpenseFormFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.continuousClock = TestClock()
      dependencies(&$0)
    }
  }

  @Test func refusesAnIncompleteExpenseAndFollowsTheFix() async {
    let store = makeStore()

    await store.send(.saveButtonTapped) {
      $0.messages = [.title: "Give the expense a title.", .amount: "Enter an amount."]
    }
    await store.send(.binding(.set(\.draft.title, "Lunch"))) {
      $0.draft.title = "Lunch"
      $0.messages[.title] = nil
    }
  }

  @Test func savesAndCloses() async {
    let saved = LockIsolated<Expense?>(nil)
    let isDismissed = LockIsolated(false)
    let store = makeStore {
      $0.database.saveExpense = { expense, _ in saved.setValue(expense) }
      $0.dismiss = DismissEffect { isDismissed.setValue(true) }
    }

    await store.send(.binding(.set(\.draft.title, "Lunch"))) { $0.draft.title = "Lunch" }
    await store.send(.binding(.set(\.draft.amountText, "12.50"))) { $0.draft.amountText = "12.50" }
    await store.send(.saveButtonTapped) { $0.isSaving = true }
    await store.finish()

    #expect(saved.value?.id == UUID(99))
    #expect(saved.value?.amountMinor == 1_250)
    #expect(isDismissed.value)
  }

  @Test func prefillsAnEditAndKeepsItsIdentity() async {
    let original = Fixture.expense(3, "Train", amount: 4_600, category: .travel, location: "North Terminal")
    let saved = LockIsolated<Expense?>(nil)
    let store = makeStore(editing: original) {
      $0.database.saveExpense = { expense, _ in saved.setValue(expense) }
      $0.dismiss = DismissEffect {}
    }
    #expect(store.state.draft.amountText == "46.00")

    await store.send(.saveButtonTapped) { $0.isSaving = true }
    await store.finish()

    #expect(saved.value?.id == original.id)
    #expect(saved.value?.createdAt == original.createdAt)
    #expect(saved.value?.location == "North Terminal")
  }

  @Test func staysOpenWhenSavingFails() async {
    struct Full: LocalizedError { var errorDescription: String? { "The disk is full." } }
    let store = makeStore(editing: Fixture.expense(3)) {
      $0.database.saveExpense = { _, _ in throw Full() }
    }

    await store.send(.saveButtonTapped) { $0.isSaving = true }
    await store.receive(\.saveFailed) {
      $0.isSaving = false
      $0.failure = "The expense could not be saved. The disk is full."
    }
  }

  @Test func fillsInTheCurrentLocation() async {
    let store = makeStore { $0.location.currentPlace = { "Central Station" } }

    await store.send(.useCurrentLocationButtonTapped) { $0.isLocating = true }
    await store.receive(\.locationResponse.success) {
      $0.isLocating = false
      $0.draft.location = "Central Station"
    }
  }

  @Test func cutsALongPlaceNameToTheLimit() async {
    let name = String(repeating: "a", count: ExpenseDraft.locationLimit + 30)
    let store = makeStore { $0.location.currentPlace = { name } }

    await store.send(.useCurrentLocationButtonTapped) { $0.isLocating = true }
    await store.receive(\.locationResponse.success) {
      $0.isLocating = false
      $0.draft.location = String(name.prefix(ExpenseDraft.locationLimit))
    }
  }

  @Test func keepsAPlaceTypedWhileTheLocationWasBeingFound() async {
    let (found, find) = AsyncStream.makeStream(of: String.self)
    let store = makeStore {
      $0.location.currentPlace = { await found.first { _ in true } ?? "" }
    }

    await store.send(.useCurrentLocationButtonTapped) { $0.isLocating = true }
    await store.send(.binding(.set(\.draft.location, "Corner cafe"))) { $0.draft.location = "Corner cafe" }
    find.yield("Central Station")
    await store.receive(\.locationResponse.success) { $0.isLocating = false }
  }

  @Test func readsOutTheFirstRefusedFieldAndAFailedSave() async {
    struct Full: LocalizedError { var errorDescription: String? { "The disk is full." } }
    let heard = LockIsolated<[String]>([])
    let store = makeStore {
      $0.announce = { message in heard.withValue { $0.append(message) } }
      $0.database.saveExpense = { _, _ in throw Full() }
    }

    await store.send(.saveButtonTapped) {
      $0.messages = [.title: "Give the expense a title.", .amount: "Enter an amount."]
    }
    await store.finish()
    await store.send(.binding(.set(\.draft.title, "Lunch"))) {
      $0.draft.title = "Lunch"
      $0.messages[.title] = nil
    }
    await store.send(.binding(.set(\.draft.amountText, "3"))) {
      $0.draft.amountText = "3"
      $0.messages = [:]
    }
    await store.send(.saveButtonTapped) { $0.isSaving = true }
    await store.receive(\.saveFailed) {
      $0.isSaving = false
      $0.failure = "The expense could not be saved. The disk is full."
    }
    await store.finish()

    #expect(heard.value == ["Give the expense a title.", "The expense could not be saved. The disk is full."])
  }

  @Test func givesUpOnALocationThatNeverComes() async {
    let clock = TestClock()
    let store = makeStore {
      $0.continuousClock = clock
      $0.location.currentPlace = { try await Task.never() }
    }

    await store.send(.useCurrentLocationButtonTapped) { $0.isLocating = true }
    await clock.advance(by: ExpenseFormFeature.locationTimeout)
    await store.receive(\.locationResponse.failure) {
      $0.isLocating = false
      $0.locationProblem = .unavailable
    }
  }

  @Test func explainsARefusedLocation() async {
    let store = makeStore { $0.location.currentPlace = { throw LocationError.denied } }

    await store.send(.useCurrentLocationButtonTapped) { $0.isLocating = true }
    await store.receive(\.locationResponse.failure) {
      $0.isLocating = false
      $0.locationProblem = .denied
    }
  }

  @Test func closesOnCancel() async {
    let isDismissed = LockIsolated(false)
    let store = makeStore { $0.dismiss = DismissEffect { isDismissed.setValue(true) } }

    await store.send(.cancelButtonTapped)
    await store.finish()
    #expect(isDismissed.value)
  }
}
