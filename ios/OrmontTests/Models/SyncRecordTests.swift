import ComposableArchitecture
import Foundation
import Testing

@testable import Ormont

struct SyncRecordTests {
  private func record(updatedAt: Int64) -> SyncRecord {
    SyncRecord(id: UUID(1), updatedAt: updatedAt, isDeleted: false, value: .expense(Fixture.expense(1)))
  }

  @Test func theLaterChangeWinsAndTheServerWinsATie() {
    #expect(SyncRecord.prefersRemote(record(updatedAt: 2), over: record(updatedAt: 1)))
    #expect(SyncRecord.prefersRemote(record(updatedAt: 1), over: record(updatedAt: 1)))
    #expect(!SyncRecord.prefersRemote(record(updatedAt: 1), over: record(updatedAt: 2)))
  }

  @Test(arguments: [
    SyncRecord.Value.expense(Fixture.expense(1, location: "Pier 9", notes: "Window table")),
    .category(ExpenseCategory(id: UUID(1), name: "Coffee", symbol: "tag.fill", color: .brass)),
    .profile(.vnd),
  ])
  func survivesThePlaintextRoundTrip(value: SyncRecord.Value) throws {
    let record = SyncRecord(id: UUID(1), updatedAt: 7, isDeleted: true, value: value)

    #expect(try SyncRecord.decode(id: UUID(1), from: record.plaintext()) == record)
  }

  @Test func writesTheAgreedEnvelope() throws {
    let record = SyncRecord(id: SyncRecord.profileID, updatedAt: 7, isDeleted: false, value: .profile(.eur))

    let json = try #require(JSONSerialization.jsonObject(with: record.plaintext()) as? [String: Any])

    #expect(Set(json.keys) == ["kind", "updatedAt", "deleted", "value"])
    #expect(json["kind"] as? String == "profile")
    #expect((json["value"] as? [String: String]) == ["currency": "EUR"])
  }
}
