import Foundation

/// How the expense list is searched, filtered and sorted.
struct ExpenseQuery: Equatable, Sendable {
  enum Sort: CaseIterable, Sendable {
    case newest, oldest, highest, lowest

    var title: String {
      switch self {
      case .newest: "Newest first"
      case .oldest: "Oldest first"
      case .highest: "Highest amount"
      case .lowest: "Lowest amount"
      }
    }

    var isByDate: Bool { self == .newest || self == .oldest }
  }

  enum Period: CaseIterable, Sendable {
    case all, thisMonth, lastMonth, custom

    var title: String {
      switch self {
      case .all: "All time"
      case .thisMonth: "This month"
      case .lastMonth: "Last month"
      case .custom: "Custom range"
      }
    }
  }

  var sort = Sort.newest
  var categoryIDs: Set<ExpenseCategory.ID> = []
  var period = Period.all
  var customStart: Day
  var customEnd: Day
  var search = ""

  init(today: Day, calendar: Calendar) {
    customStart = today.adding(.day, -30, calendar: calendar)
    customEnd = today
  }

  var activeFilterCount: Int {
    (categoryIDs.isEmpty ? 0 : 1) + (period == .all ? 0 : 1)
  }

  var isNarrowing: Bool {
    activeFilterCount > 0 || !search.isEmpty
  }

  mutating func clearFilters() {
    categoryIDs = []
    period = .all
  }

  func results(from expenses: [Expense], today: Day, calendar: Calendar) -> [Expense] {
    let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let lastMonth = today.adding(.month, -1, calendar: calendar)

    return
      expenses
      .filter { expense in
        guard categoryIDs.isEmpty || categoryIDs.contains(expense.categoryID) else { return false }
        switch period {
        case .all: break
        case .thisMonth: guard expense.day.isSameMonth(as: today) else { return false }
        case .lastMonth: guard expense.day.isSameMonth(as: lastMonth) else { return false }
        case .custom: guard expense.day >= customStart, expense.day <= customEnd else { return false }
        }
        guard !needle.isEmpty else { return true }
        return [expense.title, expense.notes, expense.location]
          .contains { $0?.localizedStandardContains(needle) == true }
      }
      .sorted { lhs, rhs in
        switch sort {
        case .newest: (lhs.day, lhs.createdAt) > (rhs.day, rhs.createdAt)
        case .oldest: (lhs.day, lhs.createdAt) < (rhs.day, rhs.createdAt)
        case .highest: (lhs.amountMinor, lhs.day, lhs.createdAt) > (rhs.amountMinor, rhs.day, rhs.createdAt)
        case .lowest: (lhs.amountMinor, rhs.day, rhs.createdAt) < (rhs.amountMinor, lhs.day, lhs.createdAt)
        }
      }
  }

  /// Sorted by date the list is grouped by day; sorted by amount it is one run of rows.
  func sections(from expenses: [Expense], today: Day, calendar: Calendar) -> [ExpenseSection] {
    let results = results(from: expenses, today: today, calendar: calendar)
    guard !results.isEmpty else { return [] }
    guard sort.isByDate else { return [ExpenseSection(day: nil, expenses: results)] }

    return results.reduce(into: []) { sections, expense in
      if sections.last?.day == expense.day {
        sections[sections.count - 1].expenses.append(expense)
      } else {
        sections.append(ExpenseSection(day: expense.day, expenses: [expense]))
      }
    }
  }
}

struct ExpenseSection: Equatable, Identifiable, Sendable {
  var day: Day?
  var expenses: [Expense]

  var id: Day? { day }
  var totalMinor: Int64 { expenses.reduce(0) { $0 + $1.amountMinor } }
}
