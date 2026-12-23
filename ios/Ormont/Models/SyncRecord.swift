import Foundation

/// One thing as it travels between devices. It is encrypted whole, so the server learns neither what it is nor when it changed.
struct SyncRecord: Equatable, Identifiable, Sendable {
  /// Encryption hides what a record says but not how long it is.
  static let paddedTo = 256

  enum Value: Equatable, Sendable {
    case expense(Expense)
    case category(ExpenseCategory)
    case profile(Currency)
  }

  /// The account's own settings travel as a record with a fixed id.
  static let profileID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

  var id: UUID
  /// Milliseconds since 1970, set by the device that made the change.
  var updatedAt: Int64
  var isDeleted: Bool
  var value: Value
}

/// A record together with the server sequence number it is stored under, or 0 if the server never had it.
struct VersionedRecord: Equatable, Sendable {
  var record: SyncRecord
  var seq: Int64
}

extension SyncRecord {
  /// When a record changed both here and on the server, the later change is kept; on a tie, the server's.
  static func prefersRemote(_ remote: SyncRecord, over local: SyncRecord) -> Bool {
    remote.updatedAt >= local.updatedAt
  }
}

extension SyncRecord: Codable {
  private enum CodingKeys: String, CodingKey {
    case kind, updatedAt, deleted, value
  }

  private enum Kind: String, Codable {
    case expense, category, profile
  }

  private struct Profile: Codable {
    var currency: Currency
  }

  /// The id is not part of the plaintext: it travels beside the sealed box and is authenticated by it.
  static func decode(id: UUID, from plaintext: Data) throws -> SyncRecord {
    let decoder = JSONDecoder()
    decoder.userInfo[.recordID] = id
    return try decoder.decode(SyncRecord.self, from: plaintext)
  }

  /// Filled up with spaces, which JSON ignores, so that the length says little about the content. "true" is
  /// a letter shorter than "false": one more space keeps a deletion exactly as long as what it deletes.
  func plaintext() throws -> Data {
    var json = try JSONEncoder().encode(self)
    if isDeleted { json.append(UInt8(ascii: " ")) }
    let missing = (Self.paddedTo - json.count % Self.paddedTo) % Self.paddedTo
    return json + Data(repeating: UInt8(ascii: " "), count: missing)
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = decoder.userInfo[.recordID] as! UUID
    updatedAt = try container.decode(Int64.self, forKey: .updatedAt)
    isDeleted = try container.decode(Bool.self, forKey: .deleted)
    switch try container.decode(Kind.self, forKey: .kind) {
    case .expense: value = .expense(try container.decode(Expense.self, forKey: .value))
    case .category: value = .category(try container.decode(ExpenseCategory.self, forKey: .value))
    case .profile: value = .profile(try container.decode(Profile.self, forKey: .value).currency)
    }
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(updatedAt, forKey: .updatedAt)
    try container.encode(isDeleted, forKey: .deleted)
    switch value {
    case .expense(let expense):
      try container.encode(Kind.expense, forKey: .kind)
      try container.encode(expense, forKey: .value)
    case .category(let category):
      try container.encode(Kind.category, forKey: .kind)
      try container.encode(category, forKey: .value)
    case .profile(let currency):
      try container.encode(Kind.profile, forKey: .kind)
      try container.encode(Profile(currency: currency), forKey: .value)
    }
  }
}

extension CodingUserInfoKey {
  fileprivate static let recordID = CodingUserInfoKey(rawValue: "recordID")!
}
