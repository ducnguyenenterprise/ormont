import ComposableArchitecture
import Foundation

/// The device's own storage. Everything is scoped to one account.
@DependencyClient
struct DatabaseClient: Sendable {
  /// Switches between the file on this device and a new, empty in-memory store for the sample account.
  var use: @Sendable (_ store: Store) throws -> Void

  var createAccount:
    @Sendable (_ account: Account, _ credentials: AccountCredentials, _ isFromServer: Bool) async throws -> Void
  var account: @Sendable (_ id: Account.ID) async throws -> StoredAccount?
  var accountByEmail: @Sendable (_ email: String) async throws -> StoredAccount?
  var renameAccount: @Sendable (_ id: Account.ID, _ email: String) async throws -> Void
  var deleteAccount: @Sendable (_ id: Account.ID) async throws -> Void

  var library: @Sendable (_ account: Account.ID) -> AsyncThrowingStream<Library, any Error> = { _ in .finished() }
  var saveExpense: @Sendable (_ expense: Expense, _ account: Account.ID) async throws -> Void
  var deleteExpense: @Sendable (_ id: Expense.ID, _ account: Account.ID) async throws -> Void
  var restoreExpense: @Sendable (_ id: Expense.ID, _ account: Account.ID) async throws -> Void
  var saveCategory: @Sendable (_ category: ExpenseCategory, _ account: Account.ID) async throws -> Void
  /// Moves the category's expenses to Other before removing it.
  var deleteCategory: @Sendable (_ id: ExpenseCategory.ID, _ account: Account.ID) async throws -> Void

  var syncSettings: @Sendable (_ account: Account.ID) async throws -> SyncSettings
  var saveSyncSettings: @Sendable (_ settings: SyncSettings, _ account: Account.ID) async throws -> Void
  /// Marks every record as unsent and starts reading from the beginning again.
  var forgetServer: @Sendable (_ account: Account.ID) async throws -> Void
  /// How many changes on this device the server has not seen yet.
  var pendingChangeCount: @Sendable (_ account: Account.ID) -> AsyncThrowingStream<Int, any Error> = { _ in .finished()
  }
  var pendingChanges: @Sendable (_ account: Account.ID, _ limit: Int) async throws -> [VersionedRecord]
  var markPushed: @Sendable (_ records: [VersionedRecord], _ account: Account.ID) async throws -> Void
  var merge: @Sendable (_ remote: [VersionedRecord], _ account: Account.ID) async throws -> Void

  enum Store: Equatable, Sendable {
    case device, sample
  }
}

struct StoredAccount: Equatable, Sendable {
  var account: Account
  var credentials: AccountCredentials
}

extension DatabaseClient: TestDependencyKey {
  static let testValue = Self()
}

extension DependencyValues {
  var database: DatabaseClient {
    get { self[DatabaseClient.self] }
    set { self[DatabaseClient.self] = newValue }
  }
}
