import ComposableArchitecture
import Foundation
import OrmontCore

/// The Rust core. Key derivation is deliberately slow, so those calls run off the caller's thread.
@DependencyClient
struct CryptoClient: Sendable {
  var createAccountKeys: @Sendable (_ password: String) async throws -> NewAccountKeys
  var deriveAuthKey: @Sendable (_ password: String, _ salt: Data, _ params: KdfParams) async throws -> Data
  var unlock: @Sendable (_ password: String, _ credentials: AccountCredentials) async throws -> UnlockedKeys
  var seal: @Sendable (_ plaintext: Data, _ recordID: UUID, _ dataKey: Data) throws -> Data
  var open: @Sendable (_ sealed: Data, _ recordID: UUID, _ dataKey: Data) throws -> Data
}

extension CryptoClient: DependencyKey {
  static let liveValue = CryptoClient(
    createAccountKeys: { password in
      try await Task.detached { try OrmontCore.createAccountKeys(password: password) }.value
    },
    deriveAuthKey: { password, salt, params in
      try await Task.detached { try OrmontCore.deriveAuthKey(password: password, salt: salt, params: params) }.value
    },
    unlock: { password, credentials in
      try await Task.detached {
        try unlockAccount(
          password: password,
          salt: credentials.salt,
          params: credentials.params,
          wrappedDataKey: credentials.wrappedDataKey
        )
      }.value
    },
    seal: { plaintext, recordID, dataKey in
      try sealRecord(dataKey: dataKey, recordId: recordID.uuidString, plaintext: plaintext)
    },
    open: { sealed, recordID, dataKey in
      try openRecord(dataKey: dataKey, recordId: recordID.uuidString, sealed: sealed)
    }
  )

  static let testValue = CryptoClient()
}

extension DependencyValues {
  var crypto: CryptoClient {
    get { self[CryptoClient.self] }
    set { self[CryptoClient.self] = newValue }
  }
}
