import Foundation

/// Amounts are whole minor units (cents, or dong) so that no sum is ever off by a rounding error.
enum Money {
  static let maxDigits = 12

  enum ParseError: Error, Equatable {
    case empty
    case notANumber
    case notPositive
    case tooManyDecimals(allowed: Int)
    case tooManyDigits
  }

  /// Reads what a person typed, using the locale's decimal and grouping separators.
  static func parse(_ text: String, currency: Currency, locale: Locale) throws(ParseError) -> Int64 {
    let decimalSeparator = locale.decimalSeparator ?? "."
    let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty else { throw .empty }

    let parts = input.components(separatedBy: decimalSeparator)
    guard parts.count <= 2 else { throw .notANumber }
    let groups = locale.groupingSeparator.map { parts[0].components(separatedBy: $0) } ?? [parts[0]]
    // A separator anywhere else is a slip, and dropping it would change the amount a hundredfold.
    if groups.count > 1 {
      guard groups[0].first != "0", !groups[0].isEmpty, groups.last?.count == 3 else { throw .notANumber }
    }
    let ungrouped = groups.joined()
    let fraction = parts.count == 2 ? parts[1] : ""
    let typed = ungrouped + fraction
    guard !typed.isEmpty, typed.allSatisfy({ ("0"..."9").contains($0) }) else { throw .notANumber }

    let whole = ungrouped.drop { $0 == "0" }
    guard fraction.count <= currency.fractionDigits else { throw .tooManyDecimals(allowed: currency.fractionDigits) }

    let digits = whole + fraction + String(repeating: "0", count: currency.fractionDigits - fraction.count)
    guard digits.count <= maxDigits else { throw .tooManyDigits }
    guard let minorUnits = Int64(digits), minorUnits > 0 else { throw .notPositive }
    return minorUnits
  }

  static func format(_ minorUnits: Int64, currency: Currency, locale: Locale) -> String {
    decimal(minorUnits, currency: currency).formatted(.currency(code: currency.code).locale(locale))
  }

  /// The amount as a person would type it, to pre-fill the edit form.
  static func editingText(_ minorUnits: Int64, currency: Currency, locale: Locale) -> String {
    decimal(minorUnits, currency: currency)
      .formatted(.number.grouping(.never).precision(.fractionLength(currency.fractionDigits)).locale(locale))
  }

  private static func decimal(_ minorUnits: Int64, currency: Currency) -> Decimal {
    Decimal(minorUnits) / pow(Decimal(10), currency.fractionDigits)
  }
}
