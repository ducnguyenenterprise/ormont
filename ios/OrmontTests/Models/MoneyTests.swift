import Foundation
import Testing

@testable import Ormont

struct MoneyTests {
  let us = Locale(identifier: "en_US")
  let vietnam = Locale(identifier: "vi_VN")

  @Test(arguments: [
    ("12", 1_200), ("12.5", 1_250), ("12.05", 1_205), ("0.01", 1), ("1,234.56", 123_456), (" 7 ", 700),
  ])
  func readsDollars(text: String, minorUnits: Int64) throws {
    #expect(try Money.parse(text, currency: .usd, locale: us) == minorUnits)
  }

  @Test func readsTheLocalesSeparators() throws {
    #expect(try Money.parse("1.234,5", currency: .eur, locale: vietnam) == 123_450)
    #expect(try Money.parse("25.000", currency: .vnd, locale: vietnam) == 25_000)
  }

  @Test(arguments: [
    ("de_DE", "12.50"), ("de_DE", "0.500"), ("de_DE", ".500"), ("en_US", "12,50"), ("en_US", "1,25.00"),
  ])
  func refusesAMisplacedGroupingSeparator(locale: String, text: String) {
    let locale = Locale(identifier: locale)
    #expect(throws: Money.ParseError.misplacedSeparator(decimal: locale.decimalSeparator!)) {
      try Money.parse(text, currency: .usd, locale: locale)
    }
  }

  @Test(arguments: ["1,2,345", "12,345,67", "1,23,456,789", "1,2345", "1234,567"])
  func refusesGroupsOfTheWrongSize(text: String) {
    #expect(throws: Money.ParseError.misplacedSeparator(decimal: ".")) {
      try Money.parse(text, currency: .usd, locale: us)
    }
  }

  @Test func readsIndianGrouping() throws {
    #expect(try Money.parse("12,34,567", currency: .usd, locale: Locale(identifier: "en_IN")) == 123_456_700)
  }

  /// The keyboard types a plain space where the locale groups with a narrow one.
  @Test(arguments: ["1 234,50", "1\u{202F}234,50", "1\u{A0}234,50", "1234,50"])
  func readsGroupsSetApartByAnySpace(text: String) throws {
    #expect(try Money.parse(text, currency: .eur, locale: Locale(identifier: "fr_FR")) == 123_450)
  }

  @Test func namesTheDecimalSeparatorToUse() {
    #expect(Money.ParseError.misplacedSeparator(decimal: ",").message == "Use “,” for decimals.")
  }

  @Test(arguments: [("de_DE", "1.250,50"), ("en_US", "1,250.50")])
  func readsGroupedThousands(locale: String, text: String) throws {
    #expect(try Money.parse(text, currency: .usd, locale: Locale(identifier: locale)) == 125_050)
  }

  @Test(arguments: [
    ("", Money.ParseError.empty),
    ("abc", .notANumber),
    ("1.2.3", .notANumber),
    (".", .notANumber),
    ("-5", .notANumber),
    ("0", .notPositive),
    ("0.00", .notPositive),
    ("1.234", .tooManyDecimals(allowed: 2)),
    ("10000000000.00", .tooManyDigits),
  ])
  func refusesWithTheReason(text: String, error: Money.ParseError) {
    #expect(throws: error) { try Money.parse(text, currency: .usd, locale: us) }
  }

  @Test func currenciesWithoutDecimalsRefuseThem() {
    #expect(throws: Money.ParseError.tooManyDecimals(allowed: 0)) {
      try Money.parse("10.5", currency: .jpy, locale: us)
    }
  }

  @Test func acceptsTwelveDigitsExactly() throws {
    #expect(try Money.parse("9999999999.99", currency: .usd, locale: us) == 999_999_999_999)
  }

  @Test func formatsEachCurrencyWithItsOwnDecimals() {
    #expect(Money.format(123_456, currency: .usd, locale: us) == "$1,234.56")
    #expect(Money.format(1_500, currency: .jpy, locale: us) == "¥1,500")
  }

  @Test func editingTextReadsBackToTheSameAmount() throws {
    for currency in Currency.allCases {
      for locale in [us, vietnam, Locale(identifier: "ar_EG"), Locale(identifier: "fa_IR")] {
        let text = Money.editingText(1_234_567, currency: currency, locale: locale)
        #expect(try Money.parse(text, currency: currency, locale: locale) == 1_234_567)
      }
    }
  }
}
