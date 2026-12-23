import ComposableArchitecture
import Foundation
import OrmontCore

/// `CoreError` in words: the generated type describes itself by its Swift name.
enum CryptoError: LocalizedError, Equatable {
  case wrongPassword
  case invalidInput
  case tampered

  init(_ error: CoreError) {
    switch error {
    case .WrongPassword: self = .wrongPassword
    case .InvalidInput: self = .invalidInput
    case .Tampered: self = .tampered
    }
  }

  var errorDescription: String? {
    switch self {
    case .wrongPassword: "The password does not open this account."
    case .invalidInput: "The account keys on this device or the server are not valid."
    case .tampered: "A record could not be decrypted. It is damaged or was altered."
    }
  }
}

private func core<Value>(_ call: () throws -> Value) throws -> Value {
  do {
    return try call()
  } catch let error as CoreError {
    throw CryptoError(error)
  }
}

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
      try await Task.detached { try core { try OrmontCore.createAccountKeys(password: password) } }.value
    },
    deriveAuthKey: { password, salt, params in
      try await Task.detached {
        try core { try OrmontCore.deriveAuthKey(password: password, salt: salt, params: params) }
      }.value
    },
    unlock: { password, credentials in
      try await Task.detached {
        try core {
          try unlockAccount(
            password: password,
            salt: credentials.salt,
            params: credentials.params,
            wrappedDataKey: credentials.wrappedDataKey
          )
        }
      }.value
    },
    seal: { plaintext, recordID, dataKey in
      try core { try sealRecord(dataKey: dataKey, recordId: recordID.uuidString, plaintext: plaintext) }
    },
    open: { sealed, recordID, dataKey in
      try core { try openRecord(dataKey: dataKey, recordId: recordID.uuidString, sealed: sealed) }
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
