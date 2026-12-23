import XCTest

/// The steps the flows are written in, the same on iPhone and iPad.
@MainActor
struct AppDriver {
  let app = XCUIApplication()
  static let password = "correct horse"

  /// Starts signed out, or in the sample account, with nothing stored on the device.
  func launch(sample: Bool = false, arguments: [String] = []) {
    app.launchArguments =
      ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + (sample ? ["-sample-data"] : []) + arguments
    app.launch()
  }

  func button(_ name: String) -> XCUIElement {
    app.buttons[name].firstMatch
  }

  /// A list row, by any part of what it reads out.
  func row(_ text: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
  }

  func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) is missing", file: file, line: line)
    element.tap()
  }

  func expect(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) is missing", file: file, line: line)
  }

  func expectGone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(element.waitForNonExistence(timeout: 10), "\(element) is still there", file: file, line: line)
  }

  func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    tap(field, file: file, line: line)
    field.typeText(text)
  }

  func replaceText(of field: XCUIElement, with text: String) {
    tap(field)
    let current = field.value as? String ?? ""
    // The caret lands where the tap did; the end of the field is past any short value.
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
  }

  /// iOS offers to invent a password; the flows type their own. A slow machine shows an empty panel for
  /// several seconds before the offer or the keyboard, and letters typed meanwhile are lost.
  func declinePasswordSuggestion() -> Bool {
    let offer = app.buttons["GenerateStrongPasswordButton"]
    var waits = 0
    while !offer.waitForExistence(timeout: 2) && !app.keyboards.firstMatch.exists && waits < 10 {
      waits += 1
    }
    guard offer.exists else { return false }
    app.buttons["xmark"].tap()
    return true
  }

  func signUp(email: String) {
    tap(button("Create account"))
    type(email, into: app.textFields["Email"])
    let password = app.secureTextFields["Password"]
    tap(password)
    if declinePasswordSuggestion() { password.tap() }
    // Return moves on to the next field, which the keyboard may be covering.
    password.typeText(Self.password + "\n")
    let confirmation = app.secureTextFields["Password again"]
    if declinePasswordSuggestion() { confirmation.tap() }
    confirmation.typeText(Self.password + "\n")
    expect(button("Add expense"))
  }

  func signIn(email: String) {
    tap(button("Sign in"))
    type(email, into: app.textFields["Email"])
    type(Self.password + "\n", into: app.secureTextFields["Password"])
    expect(button("Add expense"))
  }

  func addExpense(_ title: String, amount: String) {
    tap(button("Add expense"))
    type(title, into: app.textFields["Title"])
    type(amount, into: app.textFields["Amount"])
    tap(button("Save"))
    expect(row(title))
  }

  func choose(category name: String) {
    let picker = row("Category")
    scroll(to: picker)
    tap(picker)
    let option = button(name)
    // On iPad the first tap can be spent moving the form sheet back down as the keyboard leaves.
    if !option.waitForExistence(timeout: 3) { picker.tap() }
    tap(option)
  }

  /// The filters are a sidebar where there is room for one, and a sheet elsewhere.
  func filter(byCategory name: String) {
    let choice = app.buttons["filter-\(name)"]
    if choice.exists {
      choice.tap()
    } else {
      tap(button("Filter"))
      scroll(to: choice)
      tap(choice)
      tap(button("Done"))
    }
  }

  /// Lists only build the rows near the screen. A tall row can start on screen and still have its
  /// middle, where the tap lands, below the edge or, on a short screen, under the keyboard.
  func scroll(to element: XCUIElement) {
    var drags = 0
    while !(element.waitForExistence(timeout: 1) && element.isHittable && element.frame.midY < visibleBottom)
      && drags < 10
    {
      scrollDown()
      drags += 1
    }
  }

  /// Where the keyboard, or the search field that iPhone keeps at the bottom, starts to cover the screen.
  private var visibleBottom: CGFloat {
    let keyboard = app.keyboards.firstMatch
    if keyboard.exists { return keyboard.frame.minY }
    let search = app.searchFields.firstMatch
    let bottom = app.frame.maxY * 0.85
    return search.exists && search.frame.minY > app.frame.midY ? min(search.frame.minY, bottom) : bottom
  }

  /// A short, slow drag cannot carry a row past, and stays above the keyboard in landscape.
  /// The front list is the last in the hierarchy.
  func scrollDown() {
    let list = app.collectionViews.element(boundBy: app.collectionViews.count - 1)
    list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
      .press(
        forDuration: 0.05,
        thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)),
        withVelocity: .slow,
        thenHoldForDuration: 0.1
      )
  }

  func openSettings() {
    tap(button("Settings"))
    expect(app.navigationBars["Settings"])
  }

  func openCategories() {
    openSettings()
    scroll(to: button("Categories"))
    tap(button("Categories"))
  }
}
