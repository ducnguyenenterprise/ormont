import XCTest

/// Walks every screen and state and saves a picture of each. Skipped unless `SHOTS_DIR` is set;
/// `ios/capture-screens.sh` runs it for each appearance and orientation.
final class ScreenshotTests: XCTestCase {
  private let environment = ProcessInfo.processInfo.environment

  @MainActor
  private func start(sample: Bool = false, arguments: [String] = []) throws -> AppDriver {
    try XCTSkipIf(environment["SHOTS_DIR"] == nil, "Set SHOTS_DIR to capture screenshots.")
    continueAfterFailure = false
    XCUIDevice.shared.orientation = environment["SHOTS_ORIENTATION"] == "landscape" ? .landscapeLeft : .portrait
    var arguments = arguments
    if let textSize = environment["SHOTS_TEXT_SIZE"] {
      arguments += ["-UIPreferredContentSizeCategoryName", textSize]
    }
    let driver = AppDriver()
    driver.launch(sample: sample, arguments: arguments)
    return driver
  }

  @MainActor
  private func capture(_ name: String) throws {
    // Lets sheets and pushes finish moving.
    Thread.sleep(forTimeInterval: 1.2)
    let folder = URL(filePath: try XCTUnwrap(environment["SHOTS_DIR"]))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // Held sideways, the screenshot is a portrait picture with a tag saying how to turn it. Drawing it
    // once gives upright pixels and no tag, which every viewer shows the same way.
    let image = XCUIScreen.main.screenshot().image
    let format = UIGraphicsImageRendererFormat()
    format.scale = image.scale
    format.preferredRange = .standard
    let upright = UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in image.draw(at: .zero) }
    try upright.write(to: folder.appending(path: "\(name).png"))
  }

  @MainActor
  func testSignedOut() throws {
    let driver = try start()
    driver.expect(driver.button("Create account"))
    try capture("01-welcome")

    driver.tap(driver.button("Create account"))
    driver.expect(driver.app.textFields["Email"])
    try capture("02-sign-up")
    driver.tap(driver.app.buttons["sign-up-submit"])
    driver.expect(driver.app.staticTexts["Use at least 8 characters."])
    try capture("03-sign-up-errors")

    driver.tap(driver.app.navigationBars.buttons.firstMatch)
    driver.tap(driver.button("Sign in"))
    driver.expect(driver.app.textFields["Email"])
    try capture("04-sign-in")
    driver.type("linh@example.com", into: driver.app.textFields["Email"])
    driver.type(AppDriver.password + "\n", into: driver.app.secureTextFields["Password"])
    driver.expect(
      driver.app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'There is no account'")).firstMatch
    )
    try capture("05-sign-in-unknown-email")
    let serverSwitch = driver.app.switches["Sync from a server"]
    driver.tap(serverSwitch.switches.firstMatch.exists ? serverSwitch.switches.firstMatch : serverSwitch)
    driver.expect(driver.app.textFields["Server address"])
    try capture("06-sign-in-server")
  }

  @MainActor
  func testNewAccount() throws {
    let driver = try start()
    driver.signUp(email: "mai@example.com")
    driver.expect(driver.app.staticTexts["No expenses yet"])
    try capture("07-list-empty")

    driver.tap(driver.button("Add expense"))
    driver.expect(driver.app.textFields["Title"])
    try capture("08-add-expense")
    driver.tap(driver.button("Save"))
    driver.expect(driver.app.staticTexts["Enter an amount."])
    try capture("09-add-expense-errors")
    driver.tap(driver.button("Cancel"))

    driver.openSettings()
    try capture("10-settings-sync-off")
  }

  @MainActor
  func testSample() throws {
    let driver = try start(sample: true)
    driver.expect(driver.row("Morning flat white"))
    try capture("11-list")

    driver.scroll(to: driver.row("Lunch with Mai"))
    // Near its top edge: on a short screen the search field lies over the rest of the row.
    driver.row("Lunch with Mai").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
    driver.expect(driver.button("Delete expense"))
    try capture("12-detail")
    driver.tap(driver.button("Edit"))
    driver.expect(driver.app.textFields["Title"])
    try capture("13-edit-expense")
    driver.tap(driver.button("Cancel"))
    driver.tap(driver.button("Delete expense"))
    driver.expect(driver.button("Undo"))
    try capture("14-undo")
    driver.tap(driver.button("Undo"))
    driver.expect(driver.row("Lunch with Mai"))

    let choice = driver.app.buttons["filter-Food"]
    if !choice.exists { driver.tap(driver.button("Filter")) }
    driver.scroll(to: choice)
    driver.tap(choice)
    try capture("15-filters")
    if driver.button("Done").exists { driver.button("Done").tap() }
    try capture("16-list-filtered")
    driver.filter(byCategory: "Food")

    driver.tap(driver.button("Sort"))
    try capture("17-sort-menu")
    driver.tap(driver.button("Highest amount"))
    try capture("18-list-by-amount")

    driver.type("zzz", into: driver.app.searchFields.firstMatch)
    driver.expect(driver.app.staticTexts["No matches"])
    try capture("19-list-no-matches")
  }

  @MainActor
  func testSampleSettings() throws {
    let driver = try start(sample: true)
    driver.openSettings()
    try capture("20-settings-sample")
    driver.scroll(to: driver.button("Categories"))
    driver.tap(driver.button("Categories"))
    driver.expect(driver.app.buttons["category-Coffee"])
    try capture("21-categories")
    driver.tap(driver.button("Add category"))
    driver.expect(driver.app.textFields["Name"])
    try capture("22-category-new")
    driver.tap(driver.button("Cancel"))
    driver.app.buttons["category-Coffee"].swipeLeft()
    driver.tap(driver.button("Delete"))
    driver.expect(driver.app.alerts.firstMatch)
    try capture("23-category-delete")
  }

  /// The capture script revokes location access first, so no system prompt stands in the way.
  @MainActor
  func testLocationRefused() throws {
    let driver = try start(sample: true)
    driver.tap(driver.button("Add expense"))
    driver.scroll(to: driver.button("Use current location"))
    driver.tap(driver.button("Use current location"))
    driver.scroll(to: driver.button("Open Settings"))
    // Scrolling puts the keyboard away, so the message is not hidden behind it.
    driver.scrollDown()
    try capture("24-location-denied")
  }

  @MainActor
  func testSyncStates() throws {
    let server = environment["SHOTS_SERVER"]
    try XCTSkipIf(server == nil, "Set SHOTS_SERVER to capture the sync screens.")
    let email = "mai-\(Int(Date().timeIntervalSince1970))@example.com"
    let arguments = ["-server-url", server ?? ""]

    var driver = try start(arguments: arguments)
    driver.signUp(email: email)
    driver.addExpense("Lunch", amount: "12.50")
    driver.openSettings()
    turnOnSync(driver)
    driver.scroll(to: driver.app.staticTexts["Up to date"])
    try capture("25-settings-synced")

    // The same email again, but a different account: the server must not merge them.
    driver = try start(arguments: arguments)
    driver.signUp(email: email)
    driver.openSettings()
    turnOnSync(driver)
    driver.scroll(to: driver.button("Sign out and sign in"))
    try capture("26-settings-email-taken")
    driver.tap(driver.button("Sign out and sign in"))
    driver.type(AppDriver.password + "\n", into: driver.app.secureTextFields["Password"])
    driver.expect(driver.app.alerts.firstMatch)
    try capture("27-sign-in-replace-account")

    driver = try start(arguments: ["-server-url", "http://127.0.0.1:1"])
    driver.signUp(email: "offline@example.com")
    driver.addExpense("Lunch", amount: "12.50")
    driver.openSettings()
    turnOnSync(driver)
    driver.scroll(to: driver.app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'out of reach'")).firstMatch)
    try capture("28-settings-offline")
    driver.tap(driver.button("Done"))
    try capture("29-list-offline")
  }

  @MainActor
  private func turnOnSync(_ driver: AppDriver) {
    let toggle = driver.app.switches["Encrypted sync"]
    driver.tap(toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle)
  }
}
