/// Everything an account has recorded, as the screens need it.
struct Library: Equatable, Sendable {
  var expenses: [Expense] = []
  var customCategories: [ExpenseCategory] = []

  var categories: [ExpenseCategory] { ExpenseCategory.presets + customCategories }
}
