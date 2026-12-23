import ComposableArchitecture
import Foundation

/// Encrypted sync: whether it is on, where to, how it went. It never blocks the rest of the app.
@Reducer
struct SyncFeature {
  /// Waits for a burst of edits to end before sending them.
  static let changeDelay = Duration.seconds(2)

  enum Status: Equatable {
    case idle
    case syncing
    /// The server is out of reach; changes wait on this device.
    case offline
    case failed(String)
    /// The server holds another account under this email.
    case emailTaken
  }

  @ObservableState
  struct State: Equatable {
    let account: Account
    var settings = SyncSettings()
    var serverText = ""
    var serverMessage: String?
    var status = Status.idle
    var pendingCount = 0
    /// Asked for while another sync was running.
    var isSyncQueued = false

    init(account: Account) {
      @Dependency(\.defaultServer) var defaultServer
      self.account = account
      serverText = defaultServer?.absoluteString ?? ""
    }
  }

  enum Action: BindableAction {
    case binding(BindingAction<State>)
    case task
    case settingsLoaded(SyncSettings)
    case pendingCountChanged(Int)
    case enabledToggled(Bool)
    case syncRequested
    case syncFinished(Result<SyncSettings, any Error>)
    /// The account is being left; nothing may write its session back.
    case stopped
    case failed(any Error)
    case signInAgainButtonTapped
    case delegate(Delegate)

    @CasePathable
    enum Delegate: Equatable {
      case signInAgain(server: URL?)
    }
  }

  private enum Cancel {
    case debounce, observation, sync
  }

  @Dependency(\.continuousClock) private var clock
  @Dependency(\.database) private var database
  @Dependency(\.sync) private var sync

  var body: some ReducerOf<Self> {
    BindingReducer()
    Reduce { state, action in
      switch action {
      case .binding:
        state.serverMessage = nil
        return .none

      case .task:
        // A sample account lives in memory and has nothing to sync.
        guard !state.account.isSample else { return .none }
        return .run { [account = state.account.id] send in
          await send(.settingsLoaded(try await database.syncSettings(account)))
          for try await count in database.pendingChangeCount(account) {
            await send(.pendingCountChanged(count))
          }
        } catch: { error, send in
          await send(.failed(error))
        }
        .cancellable(id: Cancel.observation, cancelInFlight: true)

      case .settingsLoaded(let settings):
        state.settings = settings
        if let server = settings.server { state.serverText = server.absoluteString }
        return .send(.syncRequested)

      case .pendingCountChanged(let count):
        state.pendingCount = count
        guard count > 0, state.settings.isEnabled else { return .none }
        return .run { send in
          try await clock.sleep(for: Self.changeDelay)
          await send(.syncRequested)
        }
        .cancellable(id: Cancel.debounce, cancelInFlight: true)

      case .enabledToggled(true):
        guard let server = AccountForm.serverURL(state.serverText) else {
          state.serverMessage = "Enter the server address, like http://127.0.0.1:8080."
          return .none
        }
        state.serverMessage = nil
        state.settings.server = server
        state.settings.isEnabled = true
        state.status = .syncing
        return runSync(state.account.id) { try await sync.turnOn($0, server) }

      case .enabledToggled(false):
        state.settings.isEnabled = false
        return .merge(stop(&state), turnOff(state.account.id))

      case .stopped:
        return stop(&state)

      case .syncRequested:
        guard state.settings.isEnabled else { return .none }
        guard state.status != .syncing else {
          state.isSyncQueued = true
          return .none
        }
        state.status = .syncing
        return runSync(state.account.id)

      case .syncFinished(.success(let settings)):
        state.settings = settings
        state.status = .idle
        // An edit made while the sync ran may have missed it.
        let isNeededAgain = state.isSyncQueued && state.pendingCount > 0
        state.isSyncQueued = false
        return isNeededAgain ? .send(.syncRequested) : .none

      case .syncFinished(.failure(let error)):
        state.isSyncQueued = false
        switch error as? SyncError {
        case .unreachable:
          state.status = .offline
        case .emailTaken:
          // Sync stays off until the person decides which account they mean.
          state.status = .emailTaken
          state.settings.isEnabled = false
          return turnOff(state.account.id)
        case .rejected(let message):
          state.status = .failed(message)
        case .unauthorized, nil:
          state.status = .failed("Sync failed. \(error.localizedDescription)")
        }
        return .none

      case .failed(let error):
        state.status = .failed("Sync settings could not be read or saved. \(error.localizedDescription)")
        return .none

      case .signInAgainButtonTapped:
        return .send(.delegate(.signInAgain(server: state.settings.server)))

      case .delegate:
        return .none
      }
    }
  }

  private func runSync(
    _ account: Account.ID,
    after prepare: @escaping @Sendable (Account.ID) async throws -> Void = { _ in }
  ) -> Effect<Action> {
    .run { send in
      await send(
        .syncFinished(
          Result {
            try await prepare(account)
            try await sync.sync(account)
            return try await database.syncSettings(account)
          }
        )
      )
    }
    .cancellable(id: Cancel.sync, cancelInFlight: true)
  }

  private func stop(_ state: inout State) -> Effect<Action> {
    state.status = .idle
    state.isSyncQueued = false
    return .merge(.cancel(id: Cancel.debounce), .cancel(id: Cancel.sync))
  }

  private func turnOff(_ account: Account.ID) -> Effect<Action> {
    .run { _ in
      try await sync.turnOff(account)
    } catch: { error, send in
      await send(.failed(error))
    }
  }
}
