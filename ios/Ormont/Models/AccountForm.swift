import Foundation

/// The rules for what a person types to create an account or to reach a server.
enum AccountForm {
  static let minimumPasswordLength = 8

  static func emailMessage(_ email: String) -> String? {
    let parts = email.split(separator: "@", omittingEmptySubsequences: false)
    let looksValid =
      parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasPrefix(".")
      && !parts[1].hasSuffix(".") && !email.contains(where: \.isWhitespace)
    return looksValid ? nil : "Enter an email address, like name@example.com."
  }

  static func passwordMessage(_ password: String) -> String? {
    password.count >= minimumPasswordLength ? nil : "Use at least \(minimumPasswordLength) characters."
  }

  static func normalizedEmail(_ email: String) -> String {
    email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  }

  /// Accepts "host:port" as well as a full address, since that is how a local server is usually written down.
  static func serverURL(_ text: String) -> URL? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let withScheme = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
    guard let url = URL(string: withScheme), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
      url.host()?.isEmpty == false, !trimmed.contains(where: \.isWhitespace)
    else { return nil }
    return url
  }
}
