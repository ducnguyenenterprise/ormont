import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

@MainActor
struct SettingsFeatureTests {
  @Test func opensCategoriesAndAsksToSignOut() async {
    let store = TestStore(initialState: SettingsFeature.State(account: Fixture.account)) { SettingsFeature() }

    await store.send(.categoriesButtonTapped) {
      $0.categories = CategoriesFeature.State(accountID: Fixture.account.id)
    }
    await store.send(.categories(.dismiss)) { $0.categories = nil }
    await store.send(.signOutButtonTapped)
    await store.receive(\.delegate.signOut)
  }
}

@MainActor
struct MainFeatureTests {
  private func state() -> MainFeature.State {
    withDependencies(Fixture.apply) { MainFeature.State(account: Fixture.account) }
  }

  @Test func signsOut() async {
    let signedOut = LockIsolated(false)
    let store = TestStore(initialState: state()) {
      MainFeature()
    } withDependencies: {
      $0.accounts.signOut = { _ in signedOut.setValue(true) }
    }

    await store.send(.settingsButtonTapped) { $0.isSettingsPresented = true }
    await store.send(.settings(.delegate(.signOut)))
    await store.receive(\.settings.sync.stopped)
    await store.receive(\.signOutFinished)
    await store.receive(\.delegate.signedOut)
    #expect(signedOut.value)
  }

  @Test func carriesEmailAndServerToTheSignInScreen() async {
    let server = URL(string: "http://127.0.0.1:8080")!
    let store = TestStore(initialState: state()) {
      MainFeature()
    } withDependencies: {
      $0.accounts.signOut = { _ in }
    }

    await store.send(.settings(.sync(.delegate(.signInAgain(server: server)))))
    let prefill = MainFeature.SignInPrefill(email: Fixture.account.email, server: server)
    await store.receive(\.settings.sync.stopped)
    await store.receive(\.signOutFinished, prefill)
    await store.receive(\.delegate.signedOut, prefill)
  }

  @Test func saysWhenSigningOutFailed() async {
    struct Locked: LocalizedError { var errorDescription: String? { "The device is locked." } }
    let store = TestStore(initialState: state()) {
      MainFeature()
    } withDependencies: {
      $0.accounts.signOut = { _ in throw Locked() }
    }

    await store.send(.settingsButtonTapped) { $0.isSettingsPresented = true }
    await store.send(.settings(.delegate(.signOut)))
    await store.receive(\.settings.sync.stopped)
    await store.receive(\.signOutFailed) {
      $0.signOutFailure = "The device is locked."
      $0.isSettingsPresented = false
    }
  }

  @Test func catchesUpWithTheDayAndTheServerOnReturning() async {
    var initial = state()
    initial.settings.sync.settings = SyncSettings(server: URL(string: "http://127.0.0.1:8080"), isEnabled: true)
    let store = TestStore(initialState: initial) {
      MainFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.date.now = Fixture.now.addingTimeInterval(86_400)
      $0.database.syncSettings = { _ in SyncSettings() }
      $0.sync.sync = { _ in }
    }

    await store.send(.becameActive)
    await store.receive(\.expenses.dayChanged) { $0.expenses.today = Fixture.day(12, 24) }
    await store.receive(\.settings.sync.syncRequested) { $0.settings.sync.status = .syncing }
    await store.receive(\.settings.sync.syncFinished.success) {
      $0.settings.sync.status = .idle
      $0.settings.sync.settings = SyncSettings()
    }
  }

  @Test func movesToTheNextDayAtMidnight() async {
    let store = TestStore(initialState: state()) {
      MainFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.date.now = Fixture.now.addingTimeInterval(86_400)
      $0.dayChanges = {
        AsyncStream {
          $0.yield()
          $0.finish()
        }
      }
      $0.database.library = { _ in Fixture.stream() }
      $0.database.syncSettings = { _ in SyncSettings() }
      $0.database.pendingChangeCount = { _ in Fixture.stream() }
    }
    store.exhaustivity = .off

    await store.send(.task)
    await store.receive(\.expenses.dayChanged) { $0.expenses.today = Fixture.day(12, 24) }
    await store.finish()
  }

  @Test func opensSettingsAtTheTopEveryTime() async {
    var initial = state()
    initial.settings.categories = CategoriesFeature.State(accountID: Fixture.account.id)
    let store = TestStore(initialState: initial) { MainFeature() }

    await store.send(.settingsButtonTapped) {
      $0.isSettingsPresented = true
      $0.settings.categories = nil
    }
  }

  @Test func pullToRefreshAsksForASync() async {
    let store = TestStore(initialState: state()) { MainFeature() }

    await store.send(.expenses(.refreshPulled))
    await store.receive(\.settings.sync.syncRequested)
  }
}

@MainActor
struct AppFeatureTests {
  @Test func staysSignedIn() async {
    let store = TestStore(initialState: AppFeature.State.launching) {
      AppFeature()
    } withDependencies: {
      Fixture.apply(to: &$0)
      $0.accounts.restore = { Fixture.account }
    }

    await store.send(.task)
    await store.receive(\.restored) { $0 = .main(MainFeature.State(account: Fixture.account)) }
  }

  @Test func showsTheWelcomeScreenWithoutASession() async {
    let store = TestStore(initialState: AppFeature.State.launching) {
      AppFeature()
    } withDependencies: {
      $0.accounts.restore = { nil }
    }

    await store.send(.task)
    await store.receive(\.restored) { $0 = .auth(AuthFeature.State()) }
  }

  @Test func opensTheSampleWhenLaunchedIntoIt() async {
    var sample = Fixture.account
    sample.isSample = true
    let store = TestStore(initialState: AppFeature.State.launching) {
      AppFeature()
    } withDependencies: { [sample] in
      Fixture.apply(to: &$0)
      $0.launchesIntoSample = true
      $0.accounts.startSample = { sample }
    }

    await store.send(.task)
    await store.receive(\.restored) { $0 = .main(MainFeature.State(account: sample)) }
  }

  @Test func opensSignInAfterLeavingSyncToUseTheServerAccount() async {
    let server = URL(string: "http://127.0.0.1:8080")!
    let initial = withDependencies(Fixture.apply) { AppFeature.State.main(MainFeature.State(account: Fixture.account)) }
    let store = TestStore(initialState: initial) { AppFeature() }

    await store.send(.main(.delegate(.signedOut(prefill: .init(email: "mai@example.com", server: server))))) {
      var auth = AuthFeature.State()
      auth.destination = .signIn(SignInFeature.State(email: "mai@example.com", server: server))
      $0 = .auth(auth)
    }
  }
}

struct LaunchOptionsTests {
  @Test func readsTheArguments() {
    let options = LaunchOptions(arguments: ["Ormont", "-ui-testing", "-sample-data", "-server-url", "127.0.0.1:9"])

    #expect(options.isUITesting)
    #expect(options.opensSample)
    #expect(options.server?.absoluteString == "http://127.0.0.1:9")
  }

  @Test func countsDaysInTheGregorianCalendarWhateverTheDeviceShows() throws {
    var device = Calendar(identifier: .buddhist)
    device.timeZone = try #require(TimeZone(identifier: "Asia/Bangkok"))
    var dependencies = DependencyValues()
    dependencies.calendar = device

    LaunchOptions(arguments: []).apply(to: &dependencies)

    #expect(Day(Fixture.now, calendar: dependencies.calendar).year == 2026)
    // Follows the device when it travels, not the zone it was in at launch.
    #expect(dependencies.calendar.timeZone == .autoupdatingCurrent)
  }

  @Test func ignoresAServerFlagWithoutAValue() {
    #expect(LaunchOptions(arguments: ["Ormont", "-server-url"]).server == nil)
  }
}
