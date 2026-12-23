import XCTest

/// Runs against the device's real database and Keychain, so it can see what survives a relaunch.
final class SessionTests: XCTestCase {
  @MainActor
  func testSigningInSurvivesARelaunch() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    let driver = AppDriver()
    driver.app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    driver.app.launch()
    // An earlier run that stopped half way leaves its account signed in.
    if !driver.button("Create account").waitForExistence(timeout: 5) { signOut(driver) }

    driver.signUp(email: "stay-\(Int(Date().timeIntervalSince1970))@example.com")
    driver.app.terminate()
    driver.app.launch()
    driver.expect(driver.button("Add expense"))

    signOut(driver)
    driver.app.terminate()
    driver.app.launch()
    driver.expect(driver.button("Create account"))
  }

  @MainActor
  private func signOut(_ driver: AppDriver) {
    driver.openSettings()
    driver.scroll(to: driver.button("Sign out"))
    driver.tap(driver.button("Sign out"))
    driver.expect(driver.button("Create account"))
  }
}
