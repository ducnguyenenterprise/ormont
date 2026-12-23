import ComposableArchitecture
import Foundation
import OrmontCore

/// Creating, opening and leaving accounts.
@DependencyClient
struct AccountClient: Sendable {
  /// The account that is still signed in from last time, if any.
  var restore: @Sendable () async throws -> Account?
  var signUp: @Sendable (_ email: String, _ password: String, _ currency: Currency) async throws -> Account
  /// Without a server the account must already be on this device.
  var signIn:
    @Sendable (_ email: String, _ password: String, _ server: URL?, _ replacingLocal: Bool) async throws -> Account
  var startSample: @Sendable () async throws -> Account
  var signOut: @Sendable (_ account: Account) async throws -> Void
}

enum AccountError: Error, Equatable {
  case emailInUse
  case unknownEmail
  case wrongPassword
  /// This device holds another account under the same email; signing in to the server one removes it.
  case localAccountDiffers
}

extension AccountClient: DependencyKey {
  static let liveValue = AccountClient(
    restore: {
      @Dependency(\.database) var database
      @Dependency(\.keychain) var keychain
      guard let session = try keychain.load() else { return nil }
      return try await database.account(session.accountID)?.account
    },
    signUp: { email, password, currency in
      @Dependency(\.crypto) var crypto
      @Dependency(\.database) var database
      @Dependency(\.keychain) var keychain
      @Dependency(\.uuid) var uuid

      guard try await database.accountByEmail(email) == nil else { throw AccountError.emailInUse }
      let keys = try await crypto.createAccountKeys(password)
      let account = Account(id: uuid(), email: email, currency: currency)
      let credentials = AccountCredentials(salt: keys.salt, params: keys.params, wrappedDataKey: keys.wrappedDataKey)
      try await database.createAccount(account, credentials, false)
      try keychain.save(Session(accountID: account.id, dataKey: keys.dataKey, authKey: keys.authKey))
      return account
    },
    signIn: { email, password, server, replacingLocal in
      if let server {
        return try await signInFromServer(server, email: email, password: password, replacingLocal: replacingLocal)
      }
      @Dependency(\.crypto) var crypto
      @Dependency(\.database) var database
      @Dependency(\.keychain) var keychain

      guard let stored = try await database.accountByEmail(email) else { throw AccountError.unknownEmail }
      let keys: UnlockedKeys
      do {
        keys = try await crypto.unlock(password, stored.credentials)
      } catch CryptoError.wrongPassword {
        throw AccountError.wrongPassword
      }
      try keychain.save(Session(accountID: stored.account.id, dataKey: keys.dataKey, authKey: keys.authKey))
      return stored.account
    },
    startSample: {
      @Dependency(\.calendar) var calendar
      @Dependency(\.database) var database
      @Dependency(\.date.now) var now
      @Dependency(\.uuid) var uuid

      try database.use(.sample)
      let account = Account(id: uuid(), email: SampleData.email, currency: .usd, isSample: true)
      let unused = AccountCredentials(
        salt: Data(),
        params: KdfParams(memoryKib: 0, iterations: 0, parallelism: 0),
        wrappedDataKey: Data()
      )
      try await database.createAccount(account, unused, false)
      try await database.saveCategory(SampleData.coffee, account.id)
      for expense in SampleData.expenses(today: Day(now, calendar: calendar), calendar: calendar, id: { uuid() }) {
        try await database.saveExpense(expense, account.id)
      }
      return account
    },
    signOut: { account in
      @Dependency(\.database) var database
      @Dependency(\.keychain) var keychain
      @Dependency(\.sync) var sync

      guard !account.isSample else { return try database.use(.device) }
      if let token = try keychain.load()?.token, let server = try await database.syncSettings(account.id).server {
        // Signing out never waits for the network; a token that could not be revoked expires on the server.
        Task { try? await sync.endSession(server, token) }
      }
      try keychain.delete()
    }
  )

  private static func signInFromServer(
    _ server: URL,
    email: String,
    password: String,
    replacingLocal: Bool
  ) async throws -> Account {
    @Dependency(\.database) var database
    @Dependency(\.keychain) var keychain
    @Dependency(\.sync) var sync
    @Dependency(\.uuid) var uuid

    let remote: RemoteAccount
    do {
      remote = try await sync.fetchAccount(server, email, password)
    } catch SyncError.unauthorized {
      throw AccountError.wrongPassword
    }

    var local = try await database.accountByEmail(email)
    var replaced: Account?
    if let other = local, other.credentials.salt != remote.credentials.salt {
      guard replacingLocal else { throw AccountError.localAccountDiffers }
      replaced = other.account
      local = nil
    }
    let account = local?.account ?? Account(id: uuid(), email: email, currency: .usd)

    do {
      if let replaced {
        // Steps aside, and is deleted only once the account that replaces it has arrived.
        try await database.renameAccount(replaced.id, replaced.id.uuidString)
      }
      if local == nil {
        try await database.createAccount(account, remote.credentials, true)
      } else {
        // The same rule as when the sync engine signs in: a new session says nothing about what the server holds.
        try await database.forgetServer(account.id)
      }
      var settings = try await database.syncSettings(account.id)
      settings.server = server
      settings.isEnabled = true
      try await database.saveSyncSettings(settings, account.id)
      try keychain.save(
        Session(accountID: account.id, dataKey: remote.dataKey, authKey: remote.authKey, token: remote.token)
      )
      // The first pull is part of signing in: it brings the currency along with the expenses.
      try await sync.sync(account.id)
      if let replaced { try await database.deleteAccount(replaced.id) }
    } catch {
      let (isNew, replaced) = (local == nil, replaced)
      // A task of its own: leaving the screen cancels this one, and the database refuses a cancelled task.
      try await Task {
        try keychain.delete()
        if isNew { try await database.deleteAccount(account.id) }
        if let replaced { try await database.renameAccount(replaced.id, replaced.email) }
      }.value
      throw error
    }
    return try await database.account(account.id)?.account ?? account
  }

  static let testValue = AccountClient()
}

extension DependencyValues {
  var accounts: AccountClient {
    get { self[AccountClient.self] }
    set { self[AccountClient.self] = newValue }
  }
}
