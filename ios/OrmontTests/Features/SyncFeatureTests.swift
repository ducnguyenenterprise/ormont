import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

@MainActor
struct SyncFeatureTests {
  let server = URL(string: "http://127.0.0.1:8080")!
  var enabled: SyncSettings { SyncSettings(server: server, isEnabled: true) }

  private func state(_ settings: SyncSettings = SyncSettings()) -> SyncFeature.State {
    var state = SyncFeature.State(account: Fixture.account)
    state.settings = settings
    return state
  }

  @Test func syncsAtStartWhenItIsOn() async {
    let settings = enabled
    let store = TestStore(initialState: state()) {
      SyncFeature()
    } withDependencies: {
      $0.database.syncSettings = { _ in settings }
      $0.database.pendingChangeCount = { _ in Fixture.stream() }
      $0.sync.sync = { _ in }
    }

    await store.send(.task)
    await store.receive(\.settingsLoaded) {
      $0.settings = settings
      $0.serverText = "http://127.0.0.1:8080"
    }
    await store.receive(\.syncRequested) { $0.status = .syncing }
    await store.receive(\.syncFinished.success) { $0.status = .idle }
  }

  @Test func leavesTheSampleAccountAlone() async {
    var account = Fixture.account
    account.isSample = true
    let store = TestStore(initialState: SyncFeature.State(account: account)) { SyncFeature() }

    await store.send(.task)
  }

  @Test func waitsForEditsToSettleBeforeSyncing() async {
    let clock = TestClock()
    let settings = enabled
    let store = TestStore(initialState: state(settings)) {
      SyncFeature()
    } withDependencies: {
      $0.continuousClock = clock
      $0.database.syncSettings = { _ in settings }
      $0.sync.sync = { _ in }
    }

    await store.send(.pendingCountChanged(1)) { $0.pendingCount = 1 }
    await clock.advance(by: .seconds(1))
    await store.send(.pendingCountChanged(2)) { $0.pendingCount = 2 }
    await clock.advance(by: SyncFeature.changeDelay)
    await store.receive(\.syncRequested) { $0.status = .syncing }
    await store.receive(\.syncFinished.success) { $0.status = .idle }
  }

  @Test func syncsAgainForAnEditMadeWhileItWasSyncing() async {
    let settings = enabled
    let runs = LockIsolated(0)
    let (finished, finish) = AsyncStream.makeStream(of: Void.self)
    let store = TestStore(initialState: state(settings)) {
      SyncFeature()
    } withDependencies: {
      $0.continuousClock = ImmediateClock()
      $0.database.syncSettings = { _ in settings }
      $0.sync.sync = { _ in
        runs.withValue { $0 += 1 }
        if runs.value == 1 { await finished.first { _ in true } }
      }
    }

    await store.send(.syncRequested) { $0.status = .syncing }
    await store.send(.pendingCountChanged(1)) { $0.pendingCount = 1 }
    await store.receive(\.syncRequested) { $0.isSyncQueued = true }
    finish.yield()
    await store.receive(\.syncFinished.success) {
      $0.status = .idle
      $0.isSyncQueued = false
    }
    await store.receive(\.syncRequested) { $0.status = .syncing }
    await store.receive(\.syncFinished.success) { $0.status = .idle }
    #expect(runs.value == 2)
  }

  @Test func stopsARunningSyncWhenTheAccountIsLeft() async {
    let store = TestStore(initialState: state(enabled)) {
      SyncFeature()
    } withDependencies: {
      $0.sync.sync = { _ in try await Task.never() }
    }

    await store.send(.syncRequested) { $0.status = .syncing }
    await store.send(.stopped) { $0.status = .idle }
    await store.finish()
  }

  @Test func turnsOn() async {
    let settings = enabled
    let turnedOn = LockIsolated<URL?>(nil)
    let store = TestStore(initialState: state()) {
      SyncFeature()
    } withDependencies: {
      $0.database.syncSettings = { _ in settings }
      $0.sync.turnOn = { _, server in turnedOn.setValue(server) }
      $0.sync.sync = { _ in }
    }

    await store.send(\.binding.serverText, "127.0.0.1:8080") { $0.serverText = "127.0.0.1:8080" }
    await store.send(.enabledToggled(true)) {
      $0.settings = settings
      $0.status = .syncing
    }
    await store.receive(\.syncFinished.success) { $0.status = .idle }
    #expect(turnedOn.value == server)
  }

  @Test func asksForAnAddressBeforeTurningOn() async {
    let store = TestStore(initialState: state()) { SyncFeature() }

    await store.send(.enabledToggled(true)) {
      $0.serverMessage = "Enter the server address, like http://127.0.0.1:8080."
    }
  }

  @Test func turnsOff() async {
    let turnedOff = LockIsolated(false)
    let store = TestStore(initialState: state(enabled)) {
      SyncFeature()
    } withDependencies: {
      $0.sync.turnOff = { _ in turnedOff.setValue(true) }
    }

    await store.send(.enabledToggled(false)) { $0.settings.isEnabled = false }
    await store.finish()
    #expect(turnedOff.value)
  }

  @Test(arguments: [
    (SyncError.unreachable, SyncFeature.Status.offline),
    (SyncError.rejected("Too many records."), .failed("Too many records.")),
  ])
  func showsHowASyncEnded(error: SyncError, status: SyncFeature.Status) async {
    let store = TestStore(initialState: state(enabled)) {
      SyncFeature()
    } withDependencies: {
      $0.sync.sync = { _ in throw error }
    }

    await store.send(.syncRequested) { $0.status = .syncing }
    await store.receive(\.syncFinished.failure) { $0.status = status }
  }

  @Test func neverMergesAnotherAccountAndOffersToSignInToIt() async {
    let store = TestStore(initialState: state(enabled)) {
      SyncFeature()
    } withDependencies: {
      $0.sync.sync = { _ in throw SyncError.emailTaken }
      $0.sync.turnOff = { _ in }
    }

    await store.send(.syncRequested) { $0.status = .syncing }
    await store.receive(\.syncFinished.failure) {
      $0.status = .emailTaken
      $0.settings.isEnabled = false
    }
    await store.send(.signInAgainButtonTapped)
    await store.receive(\.delegate, .signInAgain(server: server))
  }
}
