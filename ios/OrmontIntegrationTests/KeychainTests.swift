import Foundation
import Testing

@testable import Ormont

/// The real Keychain, under a service of its own so that a signed-in session on this device is left alone.
struct KeychainTests {
  @Test func keepsOneSessionUntilItIsDeleted() throws {
    let keychain = KeychainClient.generic(service: "com.ormont.app.tests")
    try keychain.delete()
    var session = Session(accountID: UUID(), dataKey: Data([1]), authKey: Data([2]))

    try keychain.save(session)
    #expect(try keychain.load() == session)

    session.token = "token"
    try keychain.save(session)
    #expect(try keychain.load() == session)

    try keychain.delete()
    #expect(try keychain.load() == nil)
  }
}
