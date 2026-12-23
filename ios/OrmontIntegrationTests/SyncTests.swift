import Foundation
import GRDB
import Testing

@testable import Ormont

private let testServer = ProcessInfo.processInfo.environment["ORMONT_SERVER_URL"].flatMap(URL.init(string:))

/// Two devices syncing through a running server. Start one and pass its address:
/// `TEST_RUNNER_ORMONT_SERVER_URL=http://127.0.0.1:8080 xcodebuild test …`
@Suite(
  .enabled(
    if: testServer != nil,
    "Set TEST_RUNNER_ORMONT_SERVER_URL to a running ormont-server to run the sync tests."
  )
)
struct SyncTests {
  /// The server keeps accounts between runs.
  let email = "\(UUID().uuidString.lowercased())@example.com"
  var server: URL { testServer! }

  private func pair(
    _ phone: Device = Device(),
    _ tablet: Device = Device()
  ) async throws -> (Device, Account, Device, Account) {
    let account = try await phone.signUp(email, currency: .eur)
    try await phone.save(Device.expense("Lunch"), to: account)
    try await phone.turnOnSync(account, server: server)

    let copy = try await tablet.signIn(email, server: server)
    return (phone, account, tablet, copy)
  }

  @Test func bringsAnAccountToASecondDevice() async throws {
    let (phone, account, tablet, copy) = try await pair()

    #expect(copy.currency == .eur)
    #expect(try await tablet.library(of: copy.id).expenses == phone.library(of: account.id).expenses)
  }

  @Test func carriesEditsDeletionsAndCategoriesBothWays() async throws {
    let (phone, account, tablet, copy) = try await pair()
    let coffee = ExpenseCategory(id: UUID(), name: "Coffee", symbol: "tag.fill", color: .brass)
    let beans = Device.expense("Beans", category: coffee)
    let lunch = try #require(try await tablet.library(of: copy.id).expenses.first)

    try await tablet.run {
      try await tablet.database.saveCategory(coffee, copy.id)
      try await tablet.database.saveExpense(beans, copy.id)
      try await tablet.database.deleteExpense(lunch.id, copy.id)
    }
    try await tablet.sync(copy)
    try await phone.sync(account)

    let library = try await phone.library(of: account.id)
    #expect(library.expenses == [beans])
    #expect(library.customCategories == [coffee])
  }

  @Test func keepsTheLaterOfTwoEditsOnBothDevices() async throws {
    let (phone, account, tablet, copy) = try await pair()
    var expense = try #require(try await phone.library(of: account.id).expenses.first)

    expense.title = "Edited first"
    try await phone.save(expense, to: account)
    try await Task.sleep(for: .milliseconds(20))
    expense.title = "Edited second"
    try await tablet.save(expense, to: copy)

    try await tablet.sync(copy)
    try await phone.sync(account)

    #expect(try await phone.library(of: account.id).expenses.map(\.title) == ["Edited second"])
    #expect(try await tablet.library(of: copy.id).expenses.map(\.title) == ["Edited second"])
  }

  @Test func pagesThroughMoreRecordsThanOneRequestHolds() async throws {
    let (phone, account, tablet, copy) = try await pair()
    for number in 1...(SyncEngine.pageSize + 20) {
      try await phone.save(Device.expense("Item \(number)"), to: account)
    }

    try await phone.sync(account)
    try await tablet.sync(copy)

    #expect(try await tablet.library(of: copy.id).expenses.count == SyncEngine.pageSize + 21)
  }

  @Test func neverMergesADifferentAccountWithTheSameEmail() async throws {
    let (_, _, _, _) = try await pair()
    let stranger = Device()
    let other = try await stranger.signUp(email)

    await #expect(throws: SyncError.emailTaken) { try await stranger.turnOnSync(other, server: server) }

    await #expect(throws: AccountError.localAccountDiffers) { try await stranger.signIn(email, server: server) }
    let adopted = try await stranger.signIn(email, server: server, replacingLocal: true)
    #expect(adopted.id != other.id)
    #expect(try await stranger.library(of: adopted.id).expenses.map(\.title) == ["Lunch"])
  }

  @Test func signsInAgainOnARefusedTokenWithoutDoublingOrLosingAnything() async throws {
    let (phone, account, tablet, copy) = try await pair()
    var lunch = try #require(try await tablet.library(of: copy.id).expenses.first)
    lunch.title = "Long lunch"
    try await tablet.save(lunch, to: copy)
    try await tablet.sync(copy)
    try await phone.save(Device.expense("After expiry"), to: account)
    try await refuseToken(of: phone)

    try await phone.sync(account)
    try await tablet.sync(copy)

    for (device, id) in [(phone, account.id), (tablet, copy.id)] {
      #expect(try await device.library(of: id).expenses.map(\.title).sorted() == ["After expiry", "Long lunch"])
    }
  }

  @Test func restoresEverythingAfterTheServerLostItsData() async throws {
    let store = try DatabaseQueue()
    let phone = Device(database: .grdb { store })
    let account = try await phone.signUp(email)
    var lunch = Device.expense("Lunch")
    try await phone.save(lunch, to: account)
    try await phone.turnOnSync(account, server: server)

    let newEmail = try await loseServerData((phone, store))
    try await phone.sync(account)

    let tablet = Device()
    let copy = try await tablet.signIn(newEmail, server: server)
    #expect(try await tablet.library(of: copy.id).expenses == [lunch])

    lunch.title = "Edited afterwards"
    try await phone.save(lunch, to: account)
    try await phone.sync(account)
    try await tablet.sync(copy)
    #expect(try await tablet.library(of: copy.id).expenses == [lunch])
  }

  @Test func keepsTheNewerEditOfASecondDeviceWhenTheServerLostItsData() async throws {
    let (phoneStore, tabletStore) = (try DatabaseQueue(), try DatabaseQueue())
    let (phone, account, tablet, copy) = try await pair(
      Device(database: .grdb { phoneStore }),
      Device(database: .grdb { tabletStore })
    )
    var lunch = try #require(try await tablet.library(of: copy.id).expenses.first)
    lunch.title = "Seen by the tablet only"
    try await tablet.save(lunch, to: copy)
    try await tablet.sync(copy)

    _ = try await loseServerData((phone, phoneStore), (tablet, tabletStore))
    try await phone.sync(account)
    try await tablet.sync(copy)
    try await phone.sync(account)

    #expect(try await phone.library(of: account.id).expenses == [lunch])
    #expect(try await tablet.library(of: copy.id).expenses == [lunch])
  }

  @Test func sendsWhatOnlyThisDeviceHoldsWhenItSignsInToTheServerAgain() async throws {
    let (phoneStore, tabletStore) = (try DatabaseQueue(), try DatabaseQueue())
    let (phone, account, tablet, copy) = try await pair(
      Device(database: .grdb { phoneStore }),
      Device(database: .grdb { tabletStore })
    )
    try await phone.save(Device.expense("Dinner"), to: account)
    try await phone.sync(account)

    let newEmail = try await loseServerData((phone, phoneStore), (tablet, tabletStore))
    try await tablet.sync(copy)
    try await phone.run { try await AccountClient.liveValue.signOut(account) }
    _ = try await phone.signIn(newEmail, server: server)
    try await tablet.sync(copy)

    #expect(try await tablet.library(of: copy.id).expenses.map(\.title).sorted() == ["Dinner", "Lunch"])
  }

  private func refuseToken(of device: Device) async throws {
    try await device.run {
      var session = try #require(try device.keychain.load())
      session.token = "expired"
      try device.keychain.save(session)
    }
  }

  /// To a device, a server that lost its data is one that refuses its token and has never heard of its
  /// account. Giving the account a new address is both, and needs no way into the server.
  private func loseServerData(_ devices: (Device, DatabaseQueue)...) async throws -> String {
    let newEmail = "\(UUID().uuidString.lowercased())@example.com"
    for (device, store) in devices {
      try await store.write { try $0.execute(sql: "UPDATE account SET email = ?", arguments: [newEmail]) }
      try await refuseToken(of: device)
    }
    return newEmail
  }

  @Test func saysWhenTheServerIsOutOfReach() async throws {
    let device = Device()
    let account = try await device.signUp(email)

    await #expect(throws: SyncError.unreachable) {
      try await device.turnOnSync(account, server: URL(string: "http://127.0.0.1:1")!)
    }
  }
}
