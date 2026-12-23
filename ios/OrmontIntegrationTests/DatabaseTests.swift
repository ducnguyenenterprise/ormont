import ComposableArchitecture
import Foundation
import GRDB
import OrmontCore
import Testing

@testable import Ormont

/// The GRDB store on a real file.
struct DatabaseTests {
  /// Spaces in the name, as in the app's own "Application Support" folder.
  private let directory = FileManager.default.temporaryDirectory.appending(path: "Ormont test \(UUID())")
  private let account = Account(id: UUID(), email: "mai@example.com", currency: .eur)
  private let credentials = AccountCredentials(
    salt: Data([1]),
    params: KdfParams(memoryKib: 65_536, iterations: 3, parallelism: 1),
    wrappedDataKey: Data([2])
  )

  private func open() throws -> Device {
    let directory = directory
    return Device(database: .grdb { try DatabaseClient.openFile(in: directory) })
  }

  private func seeded() async throws -> Device {
    let device = try open()
    try await device.run { try await device.database.createAccount(account, credentials, false) }
    return device
  }

  @Test func keepsWhatWasSavedAfterReopening() async throws {
    let first = try await seeded()
    let expense = Device.expense("Lunch")
    try await first.save(expense, to: account)

    let second = try open()

    #expect(try await second.library(of: account.id).expenses == [expense])
    let stored = try await second.run { try await second.database.accountByEmail(account.email) }
    #expect(stored == StoredAccount(account: account, credentials: credentials))
  }

  @Test func deletesSoftlySoThatUndoBringsTheExpenseBack() async throws {
    let device = try await seeded()
    let expense = Device.expense("Lunch")
    try await device.save(expense, to: account)

    try await device.run { try await device.database.deleteExpense(expense.id, account.id) }
    #expect(try await device.library(of: account.id).expenses.isEmpty)

    try await device.run { try await device.database.restoreExpense(expense.id, account.id) }
    #expect(try await device.library(of: account.id).expenses == [expense])
  }

  @Test func movesExpensesToOtherWhenTheirCategoryIsDeleted() async throws {
    let device = try await seeded()
    let coffee = ExpenseCategory(id: UUID(), name: "Coffee", symbol: "tag.fill", color: .brass)
    try await device.run { try await device.database.saveCategory(coffee, account.id) }
    try await device.save(Device.expense("Beans", category: coffee), to: account)

    try await device.run { try await device.database.deleteCategory(coffee.id, account.id) }

    let library = try await device.library(of: account.id)
    #expect(library.customCategories.isEmpty)
    #expect(library.expenses.map(\.categoryID) == [ExpenseCategory.other.id])
  }

  @Test func publishesEveryChange() async throws {
    let device = try await seeded()
    let expense = Device.expense("Lunch")

    try await device.run {
      var libraries = device.database.library(account.id).makeAsyncIterator()
      #expect(try await libraries.next()?.expenses == [])

      try await device.database.saveExpense(expense, account.id)
      #expect(try await libraries.next()?.expenses == [expense])
    }
  }

  @Test func tracksWhatTheServerHasNotSeen() async throws {
    let device = try await seeded()
    try await device.save(Device.expense("Lunch"), to: account)

    let pending = try await device.run { try await device.database.pendingChanges(account.id, 100) }
    #expect(pending.count == 2)
    #expect(pending.first?.record.id == SyncRecord.profileID)

    try await device.run {
      try await device.database.markPushed(pending.map { VersionedRecord(record: $0.record, seq: 1) }, account.id)
    }
    let left = try await device.run { try await device.database.pendingChanges(account.id, 100) }
    #expect(left.isEmpty)
  }

  @Test(arguments: [(Int64(1), "Mine", true), (Int64(4_000_000_000_000), "Theirs", false)])
  func mergesByTheLaterChange(remoteUpdatedAt: Int64, title: String, stillPending: Bool) async throws {
    let device = try await seeded()
    var expense = Device.expense("Mine")
    try await device.save(expense, to: account)
    expense.title = "Theirs"
    let remote = VersionedRecord(
      record: SyncRecord(id: expense.id, updatedAt: remoteUpdatedAt, isDeleted: false, value: .expense(expense)),
      seq: 9
    )

    try await device.run { try await device.database.merge([remote], account.id) }

    #expect(try await device.library(of: account.id).expenses.map(\.title) == [title])
    let pending = try await device.run { try await device.database.pendingChanges(account.id, 100) }
    let row = pending.first { $0.record.id == expense.id }
    #expect((row != nil) == stillPending)
    #expect(row?.seq ?? 9 == 9)
  }

  @Test func sendsAndReadsEverythingAgainOnceTheServerIsForgotten() async throws {
    let device = try await seeded()
    try await device.save(Device.expense("Lunch"), to: account)

    try await device.run {
      let pending = try await device.database.pendingChanges(account.id, 100)
      try await device.database.markPushed(pending.map { VersionedRecord(record: $0.record, seq: 5) }, account.id)
      let settings = SyncSettings(server: URL(string: "http://one.local"), isEnabled: true, cursor: 5)
      try await device.database.saveSyncSettings(settings, account.id)

      try await device.database.forgetServer(account.id)

      let again = try await device.database.pendingChanges(account.id, 100)
      #expect(again.count == 2)
      #expect(again.allSatisfy { $0.seq == 0 })
      #expect(try await device.database.syncSettings(account.id).cursor == 0)
    }
  }

  private func remote(_ expense: Expense, _ title: String, updatedAt: Int64, seq: Int64) -> VersionedRecord {
    var expense = expense
    expense.title = title
    return VersionedRecord(
      record: SyncRecord(id: expense.id, updatedAt: updatedAt, isDeleted: false, value: .expense(expense)),
      seq: seq
    )
  }

  /// A slow clock must not make an edit look older than the version it was made on.
  @Test func anEditIsLaterThanTheVersionItWasMadeOn() async throws {
    let device = try await seeded()
    var expense = Device.expense("Mine")
    let ahead = Int64(Date.now.timeIntervalSince1970 * 1000) + 3_600_000
    let theirs = remote(expense, "Theirs", updatedAt: ahead, seq: 3)
    try await device.run { try await device.database.merge([theirs], account.id) }

    expense.title = "Edited here"
    try await device.save(expense, to: account)

    let pending = try await device.run { try await device.database.pendingChanges(account.id, 100) }
    #expect(try #require(pending.first { $0.record.id == expense.id }).record.updatedAt == ahead + 1)
  }

  @Test func anOlderVersionFromTheServerNeverReplacesALaterOne() async throws {
    let device = try await seeded()
    let expense = Device.expense("Mine")
    try await device.run {
      try await device.database.merge([remote(expense, "Later", updatedAt: 2_000, seq: 3)], account.id)
      try await device.database.merge([remote(expense, "Earlier", updatedAt: 1_000, seq: 4)], account.id)
    }

    #expect(try await device.library(of: account.id).expenses.map(\.title) == ["Later"])
    let pending = try await device.run { try await device.database.pendingChanges(account.id, 100) }
    #expect(pending.first { $0.record.id == expense.id }?.seq == 4)
  }

  @Test func showsAnExpenseOfAnUnknownCategoryAsOther() async throws {
    let device = try await seeded()
    let missing = ExpenseCategory(id: UUID(), name: "Elsewhere", symbol: "tag.fill", color: .brass)
    try await device.save(Device.expense("Beans", category: missing), to: account)

    #expect(try await device.library(of: account.id).expenses.map(\.categoryID) == [ExpenseCategory.other.id])
  }

  /// The other device's clock runs ahead, so its version would still look later than the edit made here.
  @Test func keepsAnEditMadeAfterSeeingAVersionThatArrivesAgain() async throws {
    let device = try await seeded()
    var expense = Device.expense("Mine")
    try await device.save(expense, to: account)
    let theirs = remote(expense, "Theirs", updatedAt: 4_000_000_000_000, seq: 7)
    try await device.run { try await device.database.merge([theirs], account.id) }

    expense.title = "Edited after seeing it"
    try await device.save(expense, to: account)
    try await device.run { try await device.database.merge([theirs], account.id) }

    #expect(try await device.library(of: account.id).expenses == [expense])
  }

  @Test func ignoresAVersionOlderThanTheOneItHas() async throws {
    let device = try await seeded()
    let expense = Device.expense("Lunch")
    let current = remote(expense, "Current", updatedAt: 100, seq: 3)
    let stale = remote(expense, "Stale", updatedAt: 200, seq: 2)

    try await device.run { try await device.database.merge([current], account.id) }
    try await device.run { try await device.database.merge([stale], account.id) }

    #expect(try await device.library(of: account.id).expenses.map(\.title) == ["Current"])
  }

  @Test func keepsTheSampleApartFromTheDevice() async throws {
    let device = try await seeded()

    try await device.run { try device.database.use(.sample) }
    let inSample = try await device.run { try await device.database.accountByEmail(account.email) }
    #expect(inSample == nil)

    try await device.run { try device.database.use(.device) }
    let onDevice = try await device.run { try await device.database.accountByEmail(account.email) }
    #expect(onDevice != nil)
  }
}
