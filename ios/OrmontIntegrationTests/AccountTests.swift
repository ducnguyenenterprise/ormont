import Foundation
import Testing

@testable import Ormont

/// Accounts with the real database and crypto, no server.
struct AccountTests {
  @Test func signsUpOutAndInAgain() async throws {
    let device = Device()

    let account = try await device.signUp("mai@example.com", currency: .vnd)
    let restored = try await device.run { try await AccountClient.liveValue.restore() }
    #expect(restored == account)

    try await device.run { try await AccountClient.liveValue.signOut(account) }
    let afterSignOut = try await device.run { try await AccountClient.liveValue.restore() }
    #expect(afterSignOut == nil)

    #expect(try await device.signIn("mai@example.com") == account)
  }

  @Test func refusesAWrongPasswordAnUnknownEmailAndASecondAccount() async throws {
    let device = Device()
    _ = try await device.signUp("mai@example.com")

    await #expect(throws: AccountError.wrongPassword) {
      try await device.run { try await AccountClient.liveValue.signIn("mai@example.com", "not this one", nil, false) }
    }
    await #expect(throws: AccountError.unknownEmail) { try await device.signIn("linh@example.com") }
    await #expect(throws: AccountError.emailInUse) { try await device.signUp("mai@example.com") }
  }

  @Test func opensASampleThatLeavesTheDeviceUntouched() async throws {
    let device = Device()

    let sample = try await device.run { try await AccountClient.liveValue.startSample() }
    let library = try await device.library(of: sample.id)
    #expect(sample.isSample)
    #expect(library.expenses.count > 30)
    #expect(library.customCategories == [SampleData.coffee])

    try await device.run { try await AccountClient.liveValue.signOut(sample) }
    let left = try await device.run { try await device.database.account(sample.id) }
    #expect(left == nil)
  }
}
