import Foundation
import GRDB
import OrmontCore

/// A stored row that takes part in sync. Deleting keeps the row, so the deletion can reach other devices.
protocol SyncedRow: Codable, FetchableRecord, PersistableRecord, Sendable {
  var updatedAt: Int64 { get set }
  var isDeleted: Bool { get set }
  var seq: Int64 { get set }
  var isDirty: Bool { get set }
  var record: SyncRecord { get }
}

extension SyncedRow {
  var versioned: VersionedRecord { VersionedRecord(record: record, seq: seq) }

  /// A change is always later than the version it was made on, even if that came from a device whose clock
  /// runs ahead.
  mutating func touch(at now: Int64) {
    updatedAt = max(now, updatedAt + 1)
    isDirty = true
  }

  /// Takes the place of an earlier version of the same row.
  mutating func succeed(_ previous: Self, at now: Int64) {
    seq = previous.seq
    updatedAt = previous.updatedAt
    touch(at: now)
  }
}

struct ExpenseRow: SyncedRow {
  static let databaseTableName = "expense"

  var accountID: UUID
  var id: UUID
  var title: String
  var amountMinor: Int64
  var day: Day
  var categoryID: UUID
  var location: String?
  var notes: String?
  var createdAt: Date
  var updatedAt: Int64
  var isDeleted = false
  var seq: Int64 = 0
  var isDirty = true

  init(_ expense: Expense, accountID: UUID, updatedAt: Int64) {
    self.accountID = accountID
    id = expense.id
    title = expense.title
    amountMinor = expense.amountMinor
    day = expense.day
    categoryID = expense.categoryID
    location = expense.location
    notes = expense.notes
    createdAt = expense.createdAt
    self.updatedAt = updatedAt
  }

  var expense: Expense {
    Expense(
      id: id,
      title: title,
      amountMinor: amountMinor,
      day: day,
      categoryID: categoryID,
      location: location,
      notes: notes,
      createdAt: createdAt
    )
  }

  var record: SyncRecord {
    SyncRecord(id: id, updatedAt: updatedAt, isDeleted: isDeleted, value: .expense(expense))
  }
}

struct CategoryRow: SyncedRow {
  static let databaseTableName = "category"

  var accountID: UUID
  var id: UUID
  var name: String
  var symbol: String
  var color: String
  var updatedAt: Int64
  var isDeleted = false
  var seq: Int64 = 0
  var isDirty = true

  init(_ category: ExpenseCategory, accountID: UUID, updatedAt: Int64) {
    self.accountID = accountID
    id = category.id
    name = category.name
    symbol = category.symbol
    color = category.color.rawValue
    self.updatedAt = updatedAt
  }

  var category: ExpenseCategory {
    ExpenseCategory(id: id, name: name, symbol: symbol, color: CategoryColor(rawValue: color) ?? .graphite)
  }

  var record: SyncRecord {
    SyncRecord(id: id, updatedAt: updatedAt, isDeleted: isDeleted, value: .category(category))
  }
}

/// The account row doubles as the profile record: its currency is what other devices need.
struct AccountRow: SyncedRow {
  static let databaseTableName = "account"

  var id: UUID
  var email: String
  var currency: Currency
  var salt: Data
  var memoryKib: UInt32
  var iterations: UInt32
  var parallelism: UInt32
  var wrappedDataKey: Data
  var server: String?
  var isSyncEnabled = false
  var cursor: Int64 = 0
  var lastSyncedAt: Date?
  var updatedAt: Int64
  var isDeleted = false
  var seq: Int64 = 0
  var isDirty = true

  init(_ account: Account, credentials: AccountCredentials, updatedAt: Int64) {
    id = account.id
    email = account.email
    currency = account.currency
    salt = credentials.salt
    memoryKib = credentials.params.memoryKib
    iterations = credentials.params.iterations
    parallelism = credentials.params.parallelism
    wrappedDataKey = credentials.wrappedDataKey
    self.updatedAt = updatedAt
  }

  var stored: StoredAccount {
    StoredAccount(
      account: Account(id: id, email: email, currency: currency),
      credentials: AccountCredentials(
        salt: salt,
        params: KdfParams(memoryKib: memoryKib, iterations: iterations, parallelism: parallelism),
        wrappedDataKey: wrappedDataKey
      )
    )
  }

  var syncSettings: SyncSettings {
    SyncSettings(
      server: server.flatMap(URL.init(string:)),
      isEnabled: isSyncEnabled,
      cursor: cursor,
      lastSyncedAt: lastSyncedAt
    )
  }

  var record: SyncRecord {
    SyncRecord(id: SyncRecord.profileID, updatedAt: updatedAt, isDeleted: false, value: .profile(currency))
  }
}
