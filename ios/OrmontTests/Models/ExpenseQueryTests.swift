import Foundation
import Testing

@testable import Ormont

struct ExpenseQueryTests {
  let expenses = [
    Fixture.expense(1, "Coffee beans", amount: 1_800, day: Fixture.day(12, 23), location: "Ridge Roasters"),
    Fixture.expense(2, "Train", amount: 4_600, day: Fixture.day(12, 2), category: .travel),
    Fixture.expense(3, "Cinema", amount: 2_400, day: Fixture.day(11, 20), category: .entertainment),
    Fixture.expense(4, "Electricity", amount: 7_800, day: Fixture.day(10, 5), category: .utilities, notes: "Higher"),
    Fixture.expense(5, "Dinner", amount: 2_400, day: Fixture.day(12, 23)),
  ]

  private func titles(_ change: (inout ExpenseQuery) -> Void) -> [String] {
    var query = ExpenseQuery(today: Fixture.today, calendar: Fixture.calendar)
    change(&query)
    return query.results(from: expenses, today: Fixture.today, calendar: Fixture.calendar).map(\.title)
  }

  @Test func sortsByDateBothWays() {
    #expect(titles { $0.sort = .newest } == ["Dinner", "Coffee beans", "Train", "Cinema", "Electricity"])
    #expect(titles { $0.sort = .oldest } == ["Electricity", "Cinema", "Train", "Coffee beans", "Dinner"])
  }

  @Test func sortsByAmountBothWaysWithNewerFirstOnATie() {
    #expect(titles { $0.sort = .highest } == ["Electricity", "Train", "Dinner", "Cinema", "Coffee beans"])
    #expect(titles { $0.sort = .lowest } == ["Coffee beans", "Dinner", "Cinema", "Train", "Electricity"])
  }

  @Test func filtersBySeveralCategories() {
    #expect(
      titles { $0.categoryIDs = [ExpenseCategory.travel.id, ExpenseCategory.utilities.id] }
        == ["Train", "Electricity"]
    )
  }

  @Test func filtersByPeriod() {
    #expect(titles { $0.period = .thisMonth } == ["Dinner", "Coffee beans", "Train"])
    #expect(titles { $0.period = .lastMonth } == ["Cinema"])
    #expect(
      titles {
        $0.period = .custom
        $0.customStart = Fixture.day(10, 5)
        $0.customEnd = Fixture.day(11, 20)
      } == ["Cinema", "Electricity"]
    )
  }

  @Test(arguments: [("ridge", "Coffee beans"), ("HIGH", "Electricity"), ("cine", "Cinema")])
  func searchesTitleNotesAndLocation(needle: String, title: String) {
    #expect(titles { $0.search = needle } == [title])
  }

  @Test func groupsByDayWhenSortedByDate() {
    let query = ExpenseQuery(today: Fixture.today, calendar: Fixture.calendar)

    let sections = query.sections(from: expenses, today: Fixture.today, calendar: Fixture.calendar)

    #expect(sections.map(\.day) == [Fixture.day(12, 23), Fixture.day(12, 2), Fixture.day(11, 20), Fixture.day(10, 5)])
    #expect(sections[0].totalMinor == 4_200)
  }

  @Test func keepsOneSectionWhenSortedByAmount() {
    var query = ExpenseQuery(today: Fixture.today, calendar: Fixture.calendar)
    query.sort = .highest

    let sections = query.sections(from: expenses, today: Fixture.today, calendar: Fixture.calendar)

    #expect(sections.map(\.day) == [nil])
    #expect(sections[0].expenses.count == 5)
  }

  @Test func summarisesTheMonthByCategoryLargestFirst() {
    let summary = MonthSummary(expenses: expenses, month: Fixture.today)

    #expect(summary.totalMinor == 8_800)
    #expect(summary.categories.map(\.categoryID) == [ExpenseCategory.travel.id, ExpenseCategory.food.id])
    #expect(summary.categories.map(\.totalMinor) == [4_600, 4_200])
  }

  @Test func countsAndClearsFilters() {
    var query = ExpenseQuery(today: Fixture.today, calendar: Fixture.calendar)
    query.categoryIDs = [ExpenseCategory.food.id]
    query.period = .lastMonth
    #expect(query.activeFilterCount == 2)

    query.clearFilters()
    #expect(query.activeFilterCount == 0)
  }
}
