import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

@MainActor
struct AuthFeatureTests {
  @Test func opensTheWaysIn() async {
    let store = TestStore(initialState: AuthFeature.State()) { AuthFeature() }

    await store.send(.createAccountButtonTapped) { $0.destination = .signUp(SignUpFeature.State()) }
    await store.send(.destination(.dismiss)) { $0.destination = nil }
    await store.send(.signInButtonTapped) { $0.destination = .signIn(SignInFeature.State()) }
  }

  @Test func startsTheSample() async {
    let sample = Account(id: UUID(1), email: SampleData.email, currency: .usd, isSample: true)
    let store = TestStore(initialState: AuthFeature.State()) {
      AuthFeature()
    } withDependencies: {
      $0.accounts.startSample = { sample }
    }

    await store.send(.exploreSampleButtonTapped) { $0.isStartingSample = true }
    await store.receive(\.sampleResponse.success) { $0.isStartingSample = false }
    await store.receive(\.delegate.signedIn)
  }

  @Test func saysWhenTheSampleCannotOpen() async {
    struct Full: LocalizedError { var errorDescription: String? { "Out of memory." } }
    let store = TestStore(initialState: AuthFeature.State()) {
      AuthFeature()
    } withDependencies: {
      $0.accounts.startSample = { throw Full() }
    }

    await store.send(.exploreSampleButtonTapped) { $0.isStartingSample = true }
    await store.receive(\.sampleResponse.failure) {
      $0.isStartingSample = false
      $0.failure = "The sample could not be opened. Out of memory."
    }
  }
}

@MainActor
struct SignUpFeatureTests {
  @Test func showsWhatIsWrongNextToEachFieldAndReadsOutTheFirst() async {
    let heard = LockIsolated<[String]>([])
    let store = TestStore(initialState: SignUpFeature.State()) {
      SignUpFeature()
    } withDependencies: {
      $0.announce = { message in heard.withValue { $0.append(message) } }
    }

    await store.send(\.binding.confirmation, "x") { $0.confirmation = "x" }
    await store.send(.submitButtonTapped) {
      $0.messages = [
        .email: "Enter an email address, like name@example.com.",
        .password: "Use at least 8 characters.",
        .confirmation: "The passwords do not match.",
      ]
    }
    await store.finish()
    #expect(heard.value == ["Enter an email address, like name@example.com."])
    await store.send(\.binding.email, "mai@example.com") {
      $0.email = "mai@example.com"
      $0.messages[.email] = nil
    }
  }

  @Test func createsTheAccountWithATidiedEmail() async {
    let asked = LockIsolated<(String, Currency)?>(nil)
    var state = SignUpFeature.State()
    state.email = " Mai@Example.com "
    state.password = "correct horse"
    state.confirmation = "correct horse"
    state.currency = .eur
    let store = TestStore(initialState: state) {
      SignUpFeature()
    } withDependencies: {
      $0.accounts.signUp = { email, _, currency in
        asked.setValue((email, currency))
        return Fixture.account
      }
    }

    await store.send(.submitButtonTapped) { $0.isWorking = true }
    await store.receive(\.response.success) { $0.isWorking = false }
    await store.receive(\.delegate.signedIn)
    #expect(asked.value?.0 == "mai@example.com")
    #expect(asked.value?.1 == .eur)
  }

  @Test func pointsToSignInWhenTheEmailIsTaken() async {
    var state = SignUpFeature.State()
    state.email = "mai@example.com"
    state.password = "correct horse"
    state.confirmation = "correct horse"
    let store = TestStore(initialState: state) {
      SignUpFeature()
    } withDependencies: {
      $0.accounts.signUp = { _, _, _ in throw AccountError.emailInUse }
    }

    await store.send(.submitButtonTapped) { $0.isWorking = true }
    await store.receive(\.response.failure) {
      $0.isWorking = false
      $0.messages[.email] = "This device already has an account for this email. Sign in instead."
    }
  }
}

@MainActor
struct SignInFeatureTests {
  private func filled(server: URL? = nil) -> SignInFeature.State {
    var state = SignInFeature.State(email: "mai@example.com", server: server)
    state.password = "correct horse"
    return state
  }

  @Test func checksTheFieldsBeforeAsking() async {
    let store = TestStore(initialState: SignInFeature.State()) { SignInFeature() }

    await store.send(\.binding.isServerShown, true) { $0.isServerShown = true }
    await store.send(.submitButtonTapped) {
      $0.messages = [
        .email: "Enter an email address, like name@example.com.",
        .password: "Enter your password.",
        .server: "Enter the server address, like http://127.0.0.1:8080.",
      ]
    }
  }

  @Test func saysWhenThePasswordIsWrong() async {
    let heard = LockIsolated<[String]>([])
    let store = TestStore(initialState: filled()) {
      SignInFeature()
    } withDependencies: {
      $0.accounts.signIn = { _, _, _, _ in throw AccountError.wrongPassword }
      $0.announce = { message in heard.withValue { $0.append(message) } }
    }

    await store.send(.submitButtonTapped) { $0.isWorking = true }
    await store.receive(\.response.failure) {
      $0.isWorking = false
      $0.failure = "The email or password is not right."
    }
    await store.finish()
    #expect(heard.value == ["The email or password is not right."])
  }

  @Test func replacesTheLocalAccountOnlyAfterBeingAsked() async {
    let server = URL(string: "http://127.0.0.1:8080")!
    let store = TestStore(initialState: filled(server: server)) {
      SignInFeature()
    } withDependencies: {
      $0.accounts.signIn = { _, _, _, replacingLocal in
        guard replacingLocal else { throw AccountError.localAccountDiffers }
        return Fixture.account
      }
    }

    await store.send(.submitButtonTapped) { $0.isWorking = true }
    await store.receive(\.response.failure) {
      $0.isWorking = false
      $0.alert = .replaceLocalAccount
    }
    await store.send(.alert(.presented(.replaceLocalAccount))) {
      $0.alert = nil
      $0.isWorking = true
    }
    await store.receive(\.response.success) { $0.isWorking = false }
    await store.receive(\.delegate.signedIn)
  }
}
