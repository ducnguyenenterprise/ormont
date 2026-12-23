import Foundation

/// What the expense form holds while a person is still typing.
struct ExpenseDraft: Equatable, Sendable {
  static let titleLimit = 80
  static let locationLimit = 120
  static let notesLimit = 500

  /// In the order the form shows them.
  enum Field: CaseIterable, Sendable {
    case title, amount, date, location, notes
  }

  var title = ""
  var amountText = ""
  var date: Date
  var categoryID = ExpenseCategory.food.id
  var location = ""
  var notes = ""

  struct Invalid: Error, Equatable {
    var messages: [Field: String]
  }

  /// Returns the expense to save, or one message for every field that needs attention.
  func expense(
    id: Expense.ID,
    createdAt: Date,
    currency: Currency,
    locale: Locale,
    now: Date,
    calendar: Calendar
  ) throws(Invalid) -> Expense {
    var messages: [Field: String] = [:]

    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if title.isEmpty {
      messages[.title] = "Give the expense a title."
    } else if title.count > Self.titleLimit {
      messages[.title] = "Keep the title to \(Self.titleLimit) characters."
    }

    var amount: Int64 = 0
    do {
      amount = try Money.parse(amountText, currency: currency, locale: locale)
    } catch {
      messages[.amount] = error.message
    }

    let day = Day(date, calendar: calendar)
    if day > Day(now, calendar: calendar) {
      messages[.date] = "The date cannot be in the future."
    }

    if (location.nilIfBlank?.count ?? 0) > Self.locationLimit {
      messages[.location] = "Keep the location to \(Self.locationLimit) characters."
    }

    if notes.count > Self.notesLimit {
      messages[.notes] = "Keep notes to \(Self.notesLimit) characters."
    }

    guard messages.isEmpty else { throw Invalid(messages: messages) }

    return Expense(
      id: id,
      title: title,
      amountMinor: amount,
      day: day,
      categoryID: categoryID,
      location: location.nilIfBlank,
      notes: notes.nilIfBlank,
      createdAt: createdAt
    )
  }
}

extension Money.ParseError {
  var message: String {
    switch self {
    case .empty: "Enter an amount."
    case .notANumber: "Use digits only."
    case .notPositive: "The amount must be more than zero."
    case .tooManyDecimals(0): "This currency has no decimals."
    case .tooManyDecimals(let allowed): "Use at most \(allowed) decimals."
    case .tooManyDigits: "Use at most \(Money.maxDigits) digits."
    case .misplacedSeparator(let decimal): "Use “\(decimal)” for decimals."
    }
  }
}

extension String {
  var nilIfBlank: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
