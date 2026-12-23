import XCTest

/// The main flows. `LandscapeExpenseFlowTests` runs every one of them again with the device on its side.
class ExpenseFlowTests: XCTestCase {
  var orientation: UIDeviceOrientation { .portrait }

  @MainActor
  private func start(sample: Bool = false) -> AppDriver {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = orientation
    let driver = AppDriver()
    driver.launch(sample: sample)
    return driver
  }

  @MainActor
  func testSignUpAddEditDeleteAndUndo() {
    let driver = start()
    driver.signUp(email: "mai@example.com")
    driver.expect(driver.app.staticTexts["No expenses yet"])

    driver.addExpense("Lunch", amount: "12.50")
    driver.expect(driver.row("$12.50"))

    // On a short screen the month summary pushes the first row under the search field.
    driver.scroll(to: driver.row("Lunch"))
    driver.tap(driver.row("Lunch"))
    driver.tap(driver.button("Edit"))
    driver.replaceText(of: driver.app.textFields["Title"], with: "Dinner")
    driver.tap(driver.button("Save"))
    driver.expect(driver.app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Dinner'")).firstMatch)

    driver.tap(driver.button("Delete expense"))
    driver.expect(driver.app.staticTexts["Deleted “Dinner”"])
    driver.tap(driver.button("Undo"))
    driver.expect(driver.row("Dinner"))
  }

  @MainActor
  func testSavingNamesEveryMissingField() {
    let driver = start()
    driver.signUp(email: "mai@example.com")

    driver.tap(driver.button("Add expense"))
    driver.tap(driver.button("Save"))

    driver.expect(driver.app.staticTexts["Give the expense a title."])
    driver.expect(driver.app.staticTexts["Enter an amount."])
    driver.tap(driver.button("Cancel"))
    driver.expect(driver.app.staticTexts["No expenses yet"])
  }

  @MainActor
  func testARefusedFormPutsTheCursorOnTheFirstFieldToFix() {
    let driver = start()
    driver.tap(driver.button("Create account"))
    driver.tap(driver.app.buttons["sign-up-submit"])
    expectFocus(driver.app.textFields["Email"])
    driver.tap(driver.app.navigationBars.buttons.firstMatch)

    driver.signUp(email: "mai@example.com")
    driver.tap(driver.button("Add expense"))
    driver.type("Lunch", into: driver.app.textFields["Title"])
    driver.tap(driver.button("Save"))
    expectFocus(driver.app.textFields["Amount"])
    driver.tap(driver.button("Cancel"))
  }

  @MainActor
  private func expectFocus(_ field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    let focused = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)
    XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, file: file, line: line)
  }

  @MainActor
  func testTurningTheDeviceNeverLaysTheFiltersOverTheList() {
    let driver = start(sample: true)
    driver.expect(driver.row("Morning flat white"))

    // Upright there is no room for the filters beside the list; on its side an iPad has it, an iPhone does not.
    let sidebar = driver.button("Manage categories")
    XCUIDevice.shared.orientation = .portrait
    driver.expectGone(sidebar)
    XCUIDevice.shared.orientation = .landscapeLeft

    if UIDevice.current.userInterfaceIdiom == .pad {
      driver.expect(sidebar)
      XCTAssertLessThan(sidebar.frame.maxX, driver.row("Morning flat white").frame.minX)
    } else {
      XCTAssertFalse(sidebar.waitForExistence(timeout: 3))
    }
  }

  @MainActor
  func testSearchFilterAndSort() {
    let driver = start(sample: true)
    driver.expect(driver.row("Morning flat white"))
    driver.filter(byCategory: "Health")
    driver.expect(driver.row("Pharmacy"))
    driver.expectGone(driver.row("Morning flat white"))
    driver.filter(byCategory: "Health")
    driver.expect(driver.row("Morning flat white"))

    driver.tap(driver.button("Sort"))
    driver.tap(driver.button("Highest amount"))
    let first = driver.app.buttons.matching(identifier: "expense-row").firstMatch
    driver.expect(first)
    XCTAssertTrue(first.label.contains("Guesthouse, two nights"), first.label)

    driver.type("zzz\n", into: driver.app.searchFields.firstMatch)
    driver.expect(driver.app.staticTexts["No matches"])
    driver.tap(driver.button("Clear search and filters"))
    driver.expect(driver.row("Guesthouse, two nights"))
  }

  @MainActor
  func testCustomCategoryFromCreationToDeletion() {
    let driver = start()
    driver.signUp(email: "mai@example.com")
    driver.openCategories()
    driver.tap(driver.button("Add category"))
    driver.type("Books", into: driver.app.textFields["Name"])
    driver.tap(driver.button("Save"))
    let books = driver.app.buttons["category-Books"]
    driver.expect(books)
    driver.tap(driver.app.navigationBars["Categories"].buttons.firstMatch)
    driver.tap(driver.button("Done"))

    driver.tap(driver.button("Add expense"))
    driver.type("Novel", into: driver.app.textFields["Title"])
    driver.type("9", into: driver.app.textFields["Amount"])
    driver.choose(category: "Books")
    driver.tap(driver.button("Save"))
    driver.expect(driver.row("Books"))

    driver.openCategories()
    driver.expect(books)
    books.swipeLeft()
    driver.tap(driver.button("Delete"))
    driver.expect(driver.app.staticTexts["Its 1 expense moves to Other."])
    driver.tap(driver.app.alerts.buttons["Delete"])
    driver.expectGone(books)
    driver.tap(driver.app.navigationBars["Categories"].buttons.firstMatch)
    driver.tap(driver.button("Done"))
    driver.expect(driver.row("Other"))
  }

  @MainActor
  func testSignOutAndSignInAgain() {
    let driver = start()
    driver.signUp(email: "mai@example.com")
    driver.addExpense("Lunch", amount: "12.50")

    driver.openSettings()
    driver.scroll(to: driver.button("Sign out"))
    driver.tap(driver.button("Sign out"))
    driver.signIn(email: "mai@example.com")

    driver.expect(driver.row("Lunch"))
  }
}

final class LandscapeExpenseFlowTests: ExpenseFlowTests {
  override var orientation: UIDeviceOrientation { .landscapeLeft }
}
