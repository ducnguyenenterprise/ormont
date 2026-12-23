import ComposableArchitecture
import Foundation

/// One round of sync for one account: sign in if needed, pull, push.
struct SyncEngine {
  static let pageSize = 100
  /// A conflict means another device wrote first; what is left after this many goes out next time.
  static let conflictRounds = 3

  let accountID: Account.ID

  @Dependency(\.crypto) private var crypto
  @Dependency(\.database) private var database
  @Dependency(\.date.now) private var now
  @Dependency(\.keychain) private var keychain

  func run() async throws {
    guard
      var session = try keychain.load(), session.accountID == accountID,
      let stored = try await database.account(accountID),
      let server = try await database.syncSettings(accountID).server
    else { return }
    let api = SyncAPI(server: server)

    if session.token == nil {
      try await startSession(&session, api, account: stored)
    }

    do {
      try await exchange(api, session: session)
    } catch SyncError.unauthorized {
      // The token has expired, or the server no longer knows it.
      try await startSession(&session, api, account: stored)
      try await exchange(api, session: session)
    }

    var settings = try await database.syncSettings(accountID)
    settings.lastSyncedAt = now
    try await database.saveSyncSettings(settings, accountID)
  }

  /// A new session says nothing about what the server still holds, which may be nothing at all. So the
  /// device forgets what it knew: the pull settles what both sides hold, and the push sends the rest.
  private func startSession(_ session: inout Session, _ api: SyncAPI, account: StoredAccount) async throws {
    session.token = try await signIn(api, account: account, authKey: session.authKey)
    try await database.forgetServer(accountID)
    // Signing out cancels this task; its session must not come back.
    try Task.checkCancellation()
    try keychain.save(session)
  }

  /// Registers the account the first time. If the email is already there, only the same account can sign in.
  private func signIn(_ api: SyncAPI, account: StoredAccount, authKey: Data) async throws -> String {
    do {
      return try await api.createAccount(
        email: account.account.email,
        credentials: account.credentials,
        authKey: authKey
      )
    } catch SyncError.emailTaken {
      do {
        return try await api.createSession(email: account.account.email, authKey: authKey).token
      } catch SyncError.unauthorized {
        throw SyncError.emailTaken
      }
    }
  }

  private func exchange(_ api: SyncAPI, session: Session) async throws {
    let token = session.token!
    try await pull(api, token: token, dataKey: session.dataKey)
    try await push(api, token: token, dataKey: session.dataKey)
  }

  private func pull(_ api: SyncAPI, token: String, dataKey: Data) async throws {
    var settings = try await database.syncSettings(accountID)
    var hasMore = true
    while hasMore {
      let page = try await api.records(since: settings.cursor, limit: Self.pageSize, token: token)
      try await database.merge(page.records.map { try open($0, with: dataKey) }, accountID)
      settings.cursor = page.nextSince
      try await database.saveSyncSettings(settings, accountID)
      hasMore = page.hasMore
    }
  }

  private func push(_ api: SyncAPI, token: String, dataKey: Data) async throws {
    var conflicts = 0
    while conflicts < Self.conflictRounds {
      let pending = try await database.pendingChanges(accountID, Self.pageSize)
      guard !pending.isEmpty else { return }

      let outgoing = try pending.map { change in
        let record = change.record
        return SyncAPI.Outgoing(
          id: record.id,
          baseSeq: change.seq,
          sealed: try crypto.seal(record.plaintext(), record.id, dataKey)
        )
      }
      let result = try await api.push(outgoing, token: token)

      // What a server sends is not to be trusted: an answer to nothing would be asked for again without end.
      guard !result.accepted.isEmpty || !result.conflicts.isEmpty else {
        throw SyncError.rejected("The server did not answer for the changes it was sent.")
      }

      let sequences = Dictionary(result.accepted.map { ($0.id, $0.seq) }, uniquingKeysWith: max)
      let accepted = pending.compactMap { change in
        sequences[change.record.id].map { VersionedRecord(record: change.record, seq: $0) }
      }
      try await database.markPushed(accepted, accountID)

      if !result.conflicts.isEmpty {
        try await database.merge(result.conflicts.map { try open($0, with: dataKey) }, accountID)
        conflicts += 1
      }
    }
  }

  private func open(_ stored: SyncAPI.Stored, with dataKey: Data) throws -> VersionedRecord {
    let plaintext = try crypto.open(stored.sealed, stored.id, dataKey)
    return VersionedRecord(record: try SyncRecord.decode(id: stored.id, from: plaintext), seq: stored.seq)
  }
}
