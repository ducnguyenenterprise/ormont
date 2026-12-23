import ComposableArchitecture
import Foundation

/// Keeps this device and the server in step.
@DependencyClient
struct SyncClient: Sendable {
  /// Fetches an account that was created on another device.
  var fetchAccount: @Sendable (_ server: URL, _ email: String, _ password: String) async throws -> RemoteAccount
  var turnOn: @Sendable (_ account: Account.ID, _ server: URL) async throws -> Void
  var turnOff: @Sendable (_ account: Account.ID) async throws -> Void
  /// Pulls what is new on the server, then pushes what is new here.
  var sync: @Sendable (_ account: Account.ID) async throws -> Void
  var endSession: @Sendable (_ server: URL, _ token: String) async throws -> Void
}

struct RemoteAccount: Equatable, Sendable {
  var credentials: AccountCredentials
  var dataKey: Data
  var authKey: Data
  var token: String
}

enum SyncError: LocalizedError, Equatable {
  case unreachable
  case unauthorized
  /// The server already has a different account under this email.
  case emailTaken
  case rejected(String)

  var errorDescription: String? {
    switch self {
    case .unreachable: "The server could not be reached."
    case .unauthorized: "The server did not accept this sign-in."
    case .emailTaken: "The server already has a different account for this email."
    case .rejected(let message): message
    }
  }
}

extension SyncClient: DependencyKey {
  static let liveValue = SyncClient(
    fetchAccount: { server, email, password in
      @Dependency(\.crypto) var crypto
      let api = SyncAPI(server: server)
      let challenge = try await api.challenge(email: email)
      let authKey = try await crypto.deriveAuthKey(password, challenge.salt, challenge.params)
      let session = try await api.createSession(email: email, authKey: authKey)
      let credentials = AccountCredentials(
        salt: challenge.salt,
        params: challenge.params,
        wrappedDataKey: session.wrappedDataKey
      )
      let keys = try await crypto.unlock(password, credentials)
      return RemoteAccount(credentials: credentials, dataKey: keys.dataKey, authKey: authKey, token: session.token)
    },
    turnOn: { account, server in
      @Dependency(\.database) var database
      @Dependency(\.keychain) var keychain
      var settings = try await database.syncSettings(account)
      if settings.server != server, var session = try keychain.load() {
        // A token belongs to the server that issued it.
        session.token = nil
        try keychain.save(session)
      }
      settings.server = server
      settings.isEnabled = true
      try await database.saveSyncSettings(settings, account)
    },
    turnOff: { account in
      @Dependency(\.database) var database
      var settings = try await database.syncSettings(account)
      settings.isEnabled = false
      try await database.saveSyncSettings(settings, account)
    },
    sync: { account in
      try await SyncEngine(accountID: account).run()
    },
    endSession: { server, token in
      try await SyncAPI(server: server).deleteSession(token: token)
    }
  )

  static let testValue = SyncClient()
}

extension DependencyValues {
  var sync: SyncClient {
    get { self[SyncClient.self] }
    set { self[SyncClient.self] = newValue }
  }
}
