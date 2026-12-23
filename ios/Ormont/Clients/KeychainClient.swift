import ComposableArchitecture
import Foundation
import Security

/// Holds the secrets of the signed-in account.
@DependencyClient
struct KeychainClient: Sendable {
  var load: @Sendable () throws -> Session?
  var save: @Sendable (_ session: Session) throws -> Void
  var delete: @Sendable () throws -> Void
}

struct KeychainError: LocalizedError, Equatable {
  var status: OSStatus

  var errorDescription: String? {
    "The secure storage of this device could not be used (code \(status))."
  }
}

extension KeychainClient: DependencyKey {
  static let liveValue = KeychainClient.generic(service: "com.ormont.app")

  static func generic(service: String) -> Self {
    let query: @Sendable () -> [CFString: Any] = {
      [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: service,
        kSecAttrAccount: "session",
      ]
    }
    return KeychainClient(
      load: {
        var item: CFTypeRef?
        let lookup = query().merging([kSecReturnData: true]) { $1 }
        let status = SecItemCopyMatching(lookup as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(Session.self, from: data)
      },
      save: { session in
        let attributes: [CFString: Any] = [
          kSecValueData: try JSONEncoder().encode(session),
          kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query() as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
          status = SecItemAdd(query().merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
      },
      delete: {
        let status = SecItemDelete(query() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
      }
    )
  }

  /// For UI tests and captures, which must start signed out and leave nothing behind.
  static func inMemory() -> Self {
    let stored = LockIsolated<Session?>(nil)
    return Self(
      load: { stored.value },
      save: { stored.setValue($0) },
      delete: { stored.setValue(nil) }
    )
  }

  static let testValue = KeychainClient()
}

extension DependencyValues {
  var keychain: KeychainClient {
    get { self[KeychainClient.self] }
    set { self[KeychainClient.self] = newValue }
  }
}
