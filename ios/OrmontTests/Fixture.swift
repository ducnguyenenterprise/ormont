import ComposableArchitecture
import Foundation

@testable import Ormont

/// One fixed moment, place and account for every test: 23 December 2026, noon, UTC, US English.
enum Fixture {
  static let now = Date(timeIntervalSince1970: 1_798_027_200)
  static let today = Day(year: 2026, month: 12, day: 23)
  static let locale = Locale(identifier: "en_US")
  static let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
  }()

  static let account = Account(id: UUID(0), email: "mai@example.com", currency: .usd)

  static func expense(
    _ number: Int,
    _ title: String = "Lunch",
    amount: Int64 = 1_000,
    day: Day = today,
    category: ExpenseCategory = .food,
    location: String? = nil,
    notes: String? = nil
  ) -> Expense {
    Expense(
      id: UUID(number),
      title: title,
      amountMinor: amount,
      day: day,
      categoryID: category.id,
      location: location,
      notes: notes,
      createdAt: now.addingTimeInterval(Double(number))
    )
  }

  static func day(_ month: Int, _ day: Int) -> Day {
    Day(year: 2026, month: month, day: day)
  }

  static func apply(to dependencies: inout DependencyValues) {
    dependencies.calendar = calendar
    dependencies.date.now = now
    dependencies.locale = locale
    dependencies.uuid = .constant(UUID(99))
  }

  static func stream<Value: Sendable>(_ values: Value...) -> AsyncThrowingStream<Value, any Error> {
    AsyncThrowingStream { continuation in
      for value in values { continuation.yield(value) }
      continuation.finish()
    }
  }
}
