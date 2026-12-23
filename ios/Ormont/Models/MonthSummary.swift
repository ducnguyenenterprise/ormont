/// The month at a glance: what was spent, and on what.
struct MonthSummary: Equatable, Sendable {
  struct CategoryTotal: Equatable, Identifiable, Sendable {
    var categoryID: ExpenseCategory.ID
    var totalMinor: Int64

    var id: ExpenseCategory.ID { categoryID }
  }

  var totalMinor: Int64
  /// Largest first.
  var categories: [CategoryTotal]

  init(expenses: [Expense], month: Day) {
    let spent = expenses.filter { $0.day.isSameMonth(as: month) }
    totalMinor = spent.reduce(0) { $0 + $1.amountMinor }
    categories = Dictionary(grouping: spent, by: \.categoryID)
      .map { id, expenses in CategoryTotal(categoryID: id, totalMinor: expenses.reduce(0) { $0 + $1.amountMinor }) }
      .sorted { ($0.totalMinor, $1.categoryID.uuidString) > ($1.totalMinor, $0.categoryID.uuidString) }
  }
}
