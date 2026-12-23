import ComposableArchitecture
import Foundation
import GRDB

extension DatabaseClient: DependencyKey {
  static let liveValue = DatabaseClient.grdb {
    try openFile(in: .applicationSupportDirectory.appending(path: "Ormont", directoryHint: .isDirectory))
  }

  /// Creates the protected folder if it is not there yet, and opens the database inside it.
  static func openFile(in directory: URL) throws -> DatabaseQueue {
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
    )
    // SQLite wants the path as it is on disk: "Application Support" has a space in it.
    return try DatabaseQueue(path: directory.appending(path: "ormont.sqlite").path(percentEncoded: false))
  }

  /// `openDevice` runs on first use, so a failure to open reaches the screen that asked.
  static func grdb(openDevice: @escaping @Sendable () throws -> DatabaseQueue) -> Self {
    let stores = Stores(openDevice: openDevice)
    @Sendable func write<T: Sendable>(_ body: @escaping @Sendable (Database, Int64) throws -> T) async throws -> T {
      @Dependency(\.date.now) var now
      let timestamp = Int64(now.timeIntervalSince1970 * 1000)
      return try await stores.current().write { try body($0, timestamp) }
    }
    @Sendable func read<T: Sendable>(_ body: @escaping @Sendable (Database) throws -> T) async throws -> T {
      try await stores.current().read(body)
    }
    @Sendable func observe<T: Equatable & Sendable>(
      _ fetch: @escaping @Sendable (Database) throws -> T
    ) -> AsyncThrowingStream<T, any Error> {
      AsyncThrowingStream { continuation in
        do {
          let cancellable = ValueObservation.tracking(fetch)
            .removeDuplicates()
            .start(
              in: try stores.current(),
              scheduling: .async(onQueue: .main),
              onError: { continuation.finish(throwing: $0) },
              onChange: { continuation.yield($0) }
            )
          continuation.onTermination = { _ in cancellable.cancel() }
        } catch {
          continuation.finish(throwing: error)
        }
      }
    }

    return Self(
      use: { try stores.use($0) },
      createAccount: { account, credentials, isFromServer in
        try await write { db, now in
          var row = AccountRow(account, credentials: credentials, updatedAt: now)
          // What the server holds must win over a placeholder written only to sign in.
          if isFromServer {
            row.updatedAt = 0
            row.isDirty = false
          }
          try row.insert(db)
        }
      },
      account: { id in
        try await read { try AccountRow.fetchOne($0, key: id)?.stored }
      },
      accountByEmail: { email in
        try await read { try AccountRow.filter(Column("email") == email).fetchOne($0)?.stored }
      },
      renameAccount: { id, email in
        try await write { db, _ in
          _ = try AccountRow.filter(Column("id") == id).updateAll(db, Column("email").set(to: email))
        }
      },
      deleteAccount: { id in
        try await write { db, _ in _ = try AccountRow.deleteOne(db, key: id) }
      },
      library: { account in
        observe { db in
          let live = Column("accountID") == account && Column("isDeleted") == false
          let categories = try CategoryRow.filter(live)
            .order(Column("name").collating(.localizedCaseInsensitiveCompare))
            .fetchAll(db).map(\.category)
          var library = Library(customCategories: categories)
          // Another device may have deleted the category, or its record may still be on the way.
          let known = Set(library.categories.map(\.id))
          library.expenses = try ExpenseRow.filter(live).fetchAll(db).map { row in
            var expense = row.expense
            if !known.contains(expense.categoryID) { expense.categoryID = ExpenseCategory.other.id }
            return expense
          }
          return library
        }
      },
      saveExpense: { expense, account in
        try await write { db, now in
          var row = ExpenseRow(expense, accountID: account, updatedAt: now)
          if let previous = try ExpenseRow.find(db, expense.id, account) { row.succeed(previous, at: now) }
          try row.save(db)
        }
      },
      deleteExpense: { id, account in
        try await write { db, now in
          try ExpenseRow.update(db, id, account, at: now) { $0.isDeleted = true }
        }
      },
      restoreExpense: { id, account in
        try await write { db, now in
          try ExpenseRow.update(db, id, account, at: now) { $0.isDeleted = false }
        }
      },
      saveCategory: { category, account in
        try await write { db, now in
          var row = CategoryRow(category, accountID: account, updatedAt: now)
          if let previous = try CategoryRow.find(db, category.id, account) { row.succeed(previous, at: now) }
          try row.save(db)
        }
      },
      deleteCategory: { id, account in
        try await write { db, now in
          let inUse = try ExpenseRow.filter(Column("accountID") == account && Column("categoryID") == id).fetchAll(db)
          for var expense in inUse {
            expense.categoryID = ExpenseCategory.other.id
            expense.touch(at: now)
            try expense.update(db)
          }
          try CategoryRow.update(db, id, account, at: now) { $0.isDeleted = true }
        }
      },
      syncSettings: { account in
        try await read { try AccountRow.find($0, key: account).syncSettings }
      },
      saveSyncSettings: { settings, account in
        try await write { db, _ in
          var row = try AccountRow.find(db, key: account)
          row.server = settings.server?.absoluteString
          row.isSyncEnabled = settings.isEnabled
          row.cursor = settings.cursor
          row.lastSyncedAt = settings.lastSyncedAt
          try row.update(db)
        }
      },
      forgetServer: { account in
        try await write { db, _ in
          let owned = Column("accountID") == account
          let unsent = [Column("seq").set(to: 0), Column("isDirty").set(to: true)]
          try ExpenseRow.filter(owned).updateAll(db, unsent)
          try CategoryRow.filter(owned).updateAll(db, unsent)
          try AccountRow.filter(Column("id") == account)
            .updateAll(db, unsent + [Column("cursor").set(to: 0), Column("lastSyncedAt").set(to: nil)])
        }
      },
      pendingChangeCount: { account in
        observe { db in
          let dirty = Column("isDirty") == true
          return try ExpenseRow.filter(dirty && Column("accountID") == account).fetchCount(db)
            + CategoryRow.filter(dirty && Column("accountID") == account).fetchCount(db)
            + AccountRow.filter(dirty && Column("id") == account).fetchCount(db)
        }
      },
      pendingChanges: { account, limit in
        try await read { db in
          let dirty = Column("isDirty") == true
          let profile = try AccountRow.filter(dirty && Column("id") == account).fetchAll(db).map(\.versioned)
          let categories = try CategoryRow.filter(dirty && Column("accountID") == account).fetchAll(db).map(\.versioned)
          let expenses = try ExpenseRow.filter(dirty && Column("accountID") == account).fetchAll(db).map(\.versioned)
          return Array((profile + categories + expenses).prefix(limit))
        }
      },
      markPushed: { records, account in
        try await write { db, _ in
          for pushed in records {
            try Self.withRow(db, matching: pushed.record, account: account) { row in
              row.seq = pushed.seq
              // A change made while the push was in flight still has to go out.
              if row.updatedAt == pushed.record.updatedAt { row.isDirty = false }
            }
          }
        }
      },
      merge: { remote, account in
        try await write { db, _ in
          for incoming in remote {
            try Self.apply(incoming, to: db, account: account)
          }
        }
      }
    )
  }

  /// Takes the server's version unless this device holds a later one, which then goes out again.
  /// A version no newer than the one the row already answers to is an echo, and would undo what came after.
  private static func apply(_ incoming: VersionedRecord, to db: Database, account: Account.ID) throws {
    var isKept = false
    try withRow(db, matching: incoming.record, account: account) { row in
      if incoming.seq <= row.seq {
        isKept = true
      } else if !SyncRecord.prefersRemote(incoming.record, over: row.record) {
        row.seq = incoming.seq
        row.isDirty = true
        isKept = true
      }
    }
    guard !isKept else { return }

    let record = incoming.record
    switch record.value {
    case .expense(let expense):
      var row = ExpenseRow(expense, accountID: account, updatedAt: record.updatedAt)
      row.isDeleted = record.isDeleted
      row.seq = incoming.seq
      row.isDirty = false
      try row.save(db)
    case .category(let category):
      var row = CategoryRow(category, accountID: account, updatedAt: record.updatedAt)
      row.isDeleted = record.isDeleted
      row.seq = incoming.seq
      row.isDirty = false
      try row.save(db)
    case .profile(let currency):
      var row = try AccountRow.find(db, key: account)
      row.currency = currency
      row.updatedAt = record.updatedAt
      row.seq = incoming.seq
      row.isDirty = false
      try row.update(db)
    }
  }

  /// Runs `change` on the stored row a record refers to, if there is one, and saves it.
  private static func withRow(
    _ db: Database,
    matching record: SyncRecord,
    account: Account.ID,
    change: (inout any SyncedRow) -> Void
  ) throws {
    let found: (any SyncedRow)? =
      switch record.value {
      case .expense: try ExpenseRow.find(db, record.id, account)
      case .category: try CategoryRow.find(db, record.id, account)
      case .profile: try AccountRow.fetchOne(db, key: account)
      }
    guard var row = found else { return }
    change(&row)
    try row.update(db)
  }
}

extension SyncedRow {
  static func find(_ db: Database, _ id: UUID, _ account: Account.ID) throws -> Self? {
    try fetchOne(db, key: ["accountID": account, "id": id])
  }

  static func update(
    _ db: Database,
    _ id: UUID,
    _ account: Account.ID,
    at now: Int64,
    change: (inout Self) -> Void
  ) throws {
    guard var row = try find(db, id, account) else { return }
    change(&row)
    row.touch(at: now)
    try row.update(db)
  }
}

/// The device file, and the throwaway store that replaces it while the sample account is open.
private final class Stores: Sendable {
  private let openDevice: @Sendable () throws -> DatabaseQueue
  private let state = LockIsolated<(device: DatabaseQueue?, sample: DatabaseQueue?)>((nil, nil))

  init(openDevice: @escaping @Sendable () throws -> DatabaseQueue) {
    self.openDevice = openDevice
  }

  func use(_ store: DatabaseClient.Store) throws {
    let sample = store == .sample ? try Self.migrated(DatabaseQueue()) : nil
    state.withValue { $0.sample = sample }
  }

  func current() throws -> DatabaseQueue {
    try state.withValue { state in
      if let sample = state.sample { return sample }
      if let device = state.device { return device }
      let device = try Self.migrated(openDevice())
      state.device = device
      return device
    }
  }

  private static func migrated(_ queue: DatabaseQueue) throws -> DatabaseQueue {
    try Schema.migrator().migrate(queue)
    return queue
  }
}
