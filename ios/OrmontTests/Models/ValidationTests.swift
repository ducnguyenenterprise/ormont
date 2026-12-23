import Foundation
import Testing

@testable import Ormont

struct ExpenseDraftTests {
  private func save(_ draft: ExpenseDraft) throws(ExpenseDraft.Invalid) -> Expense {
    try draft.expense(
      id: Fixture.account.id,
      createdAt: Fixture.now,
      currency: .usd,
      locale: Fixture.locale,
      now: Fixture.now,
      calendar: Fixture.calendar
    )
  }

  @Test func trimsTextAndDropsBlankOptionalFields() throws {
    let draft = ExpenseDraft(title: "  Lunch ", amountText: "4.50", date: Fixture.now, location: "  ", notes: "")

    let expense = try save(draft)

    #expect(expense.title == "Lunch")
    #expect(expense.amountMinor == 450)
    #expect(expense.day == Fixture.today)
    #expect(expense.location == nil)
    #expect(expense.notes == nil)
  }

  @Test func refusesALocationThatIsTooLong() throws {
    var draft = ExpenseDraft(title: "Lunch", amountText: "4", date: Fixture.now)
    draft.location = String(repeating: "a", count: ExpenseDraft.locationLimit)
    #expect(try save(draft).location?.count == ExpenseDraft.locationLimit)

    draft.location += "a"

    #expect {
      try save(draft)
    } throws: { error in
      (error as? ExpenseDraft.Invalid)?.messages.keys.map { $0 } == [.location]
    }
  }

  @Test func reportsEveryFieldAtOnce() {
    let draft = ExpenseDraft(
      title: " ",
      amountText: "",
      date: Fixture.now.addingTimeInterval(86_400),
      notes: String(repeating: "a", count: ExpenseDraft.notesLimit + 1)
    )

    #expect {
      try save(draft)
    } throws: { error in
      (error as? ExpenseDraft.Invalid)?.messages.keys.sorted { "\($0)" < "\($1)" }
        == [.amount, .date, .notes, .title]
    }
  }

  @Test func limitsTheTitle() throws {
    var draft = ExpenseDraft(amountText: "1", date: Fixture.now)
    draft.title = String(repeating: "a", count: ExpenseDraft.titleLimit)
    #expect(try save(draft).title.count == ExpenseDraft.titleLimit)

    draft.title += "a"
    #expect(throws: ExpenseDraft.Invalid.self) { try save(draft) }
  }
}

struct AccountFormTests {
  @Test(arguments: ["mai@example.com", "a.b+c@mail.co.uk"])
  func acceptsAddresses(email: String) {
    #expect(AccountForm.emailMessage(email) == nil)
  }

  @Test(arguments: ["", "mai", "mai@", "@example.com", "mai@example", "mai @example.com", "a@b@c.com", "a@.com"])
  func refusesWhatIsNotAnAddress(email: String) {
    #expect(AccountForm.emailMessage(email) != nil)
  }

  @Test func passwordNeedsEightCharacters() {
    #expect(AccountForm.passwordMessage("1234567") != nil)
    #expect(AccountForm.passwordMessage("12345678") == nil)
  }

  @Test func readsServerAddresses() {
    #expect(AccountForm.serverURL("127.0.0.1:8080")?.absoluteString == "http://127.0.0.1:8080")
    #expect(AccountForm.serverURL(" https://sync.example.com ")?.absoluteString == "https://sync.example.com")
    #expect(AccountForm.serverURL("HTTPS://sync.example.com") != nil)
    #expect(AccountForm.serverURL("") == nil)
    #expect(AccountForm.serverURL("ftp://example.com") == nil)
    #expect(AccountForm.serverURL("not an address") == nil)
  }

  @Test func categoryNamesAreUniqueIgnoringCase() {
    let coffee = ExpenseCategory(id: Fixture.account.id, name: "Coffee", symbol: "tag.fill", color: .brass)

    #expect(ExpenseCategory.nameMessage("coffee", others: [coffee]) != nil)
    #expect(ExpenseCategory.nameMessage("FOOD", others: []) != nil)
    #expect(ExpenseCategory.nameMessage("   ", others: []) != nil)
    #expect(ExpenseCategory.nameMessage(String(repeating: "a", count: 31), others: []) != nil)
    #expect(ExpenseCategory.nameMessage("Books", others: [coffee]) == nil)
  }
}
