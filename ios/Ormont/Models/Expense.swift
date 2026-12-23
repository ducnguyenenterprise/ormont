import Foundation

struct Expense: Equatable, Identifiable, Codable, Sendable {
  let id: UUID
  var title: String
  var amountMinor: Int64
  var day: Day
  var categoryID: ExpenseCategory.ID
  var location: String?
  var notes: String?
  /// Keeps a stable order between expenses of the same day.
  var createdAt: Date
}
