import ComposableArchitecture
import Foundation
import GRDB

@testable import Ormont

/// One installation of the app with the real database, crypto and sync; only the Keychain is in memory.
struct Device {
  let database: DatabaseClient
  let keychain = KeychainClient.inMemory()

  init(database: DatabaseClient = .grdb { try DatabaseQueue() }) {
    self.database = database
  }

  @discardableResult
  func run<Result: Sendable>(_ operation: @Sendable () async throws -> Result) async throws -> Result {
    try await withDependencies {
      $0.accounts = .liveValue
      $0.calendar = .current
      $0.crypto = .liveValue
      $0.database = database
      $0.date = DateGenerator { Date() }
      $0.keychain = keychain
      $0.sync = .liveValue
      $0.uuid = UUIDGenerator { UUID() }
    } operation: {
      try await operation()
    }
  }

  func library(of account: Account.ID) async throws -> Library {
    try await run {
      var iterator = database.library(account).makeAsyncIterator()
      return try await iterator.next() ?? Library()
    }
  }

  func signUp(_ email: String, currency: Currency = .usd) async throws -> Account {
    try await run { try await AccountClient.liveValue.signUp(email, Self.password, currency) }
  }

  func signIn(_ email: String, server: URL? = nil, replacingLocal: Bool = false) async throws -> Account {
    try await run { try await AccountClient.liveValue.signIn(email, Self.password, server, replacingLocal) }
  }

  func turnOnSync(_ account: Account, server: URL) async throws {
    try await run {
      try await SyncClient.liveValue.turnOn(account.id, server)
      try await SyncClient.liveValue.sync(account.id)
    }
  }

  func sync(_ account: Account) async throws {
    try await run { try await SyncClient.liveValue.sync(account.id) }
  }

  func save(_ expense: Expense, to account: Account) async throws {
    try await run { try await database.saveExpense(expense, account.id) }
  }

  static let password = "correct horse battery"

  static func expense(_ title: String, amount: Int64 = 1_250, category: ExpenseCategory = .food) -> Expense {
    Expense(
      id: UUID(),
      title: title,
      amountMinor: amount,
      day: Day(year: 2026, month: 12, day: 20),
      categoryID: category.id,
      location: "Harbour",
      notes: "Cà phê sữa",
      createdAt: Date(timeIntervalSince1970: 1_797_700_000)
    )
  }
}
