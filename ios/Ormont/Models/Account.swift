import Foundation
import OrmontCore

struct Account: Equatable, Identifiable, Sendable {
  let id: UUID
  var email: String
  var currency: Currency
  /// A sample account lives in memory only and is gone once signed out.
  var isSample = false
}

/// What a device keeps to recognise the password later. Neither the password nor a hash of it is stored.
struct AccountCredentials: Equatable, Sendable {
  var salt: Data
  var params: KdfParams
  var wrappedDataKey: Data
}

/// The secrets of the signed-in account. It lives in the Keychain and is removed on sign out.
struct Session: Equatable, Codable, Sendable {
  var accountID: Account.ID
  var dataKey: Data
  var authKey: Data
  var token: String?
}

struct SyncSettings: Equatable, Sendable {
  var server: URL?
  var isEnabled = false
  /// The last server sequence number this device has read.
  var cursor: Int64 = 0
  var lastSyncedAt: Date?
}
