import Foundation
import OrmontCore
import Testing

@testable import Ormont

/// The Rust core through its Swift bridge.
struct CryptoTests {
  let crypto = CryptoClient.liveValue

  @Test func opensWhatItSealedAndNothingElse() async throws {
    let keys = try await crypto.createAccountKeys(Device.password)
    let credentials = AccountCredentials(salt: keys.salt, params: keys.params, wrappedDataKey: keys.wrappedDataKey)

    let unlocked = try await crypto.unlock(Device.password, credentials)
    #expect(unlocked.dataKey == keys.dataKey)
    #expect(try await crypto.deriveAuthKey(Device.password, keys.salt, keys.params) == keys.authKey)
    await #expect(throws: CoreError.WrongPassword) { try await crypto.unlock("wrong password", credentials) }

    let id = UUID()
    let secret = Data("Lunch at the harbour".utf8)
    var sealed = try crypto.seal(secret, id, keys.dataKey)
    #expect(sealed.first == 1)
    #expect(sealed.range(of: secret) == nil)
    #expect(try crypto.open(sealed, id, keys.dataKey) == secret)
    #expect(throws: CoreError.Tampered) { try crypto.open(sealed, UUID(), keys.dataKey) }

    sealed[sealed.count - 1] ^= 1
    #expect(throws: CoreError.Tampered) { try crypto.open(sealed, id, keys.dataKey) }
  }
}
