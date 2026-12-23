import ComposableArchitecture
import SwiftUI

struct SyncSection: View {
  @Bindable var store: StoreOf<SyncFeature>
  @Environment(\.locale) private var locale

  var body: some View {
    Section {
      if store.account.isSample {
        Text("Sample data is never synced. Create an account to use encrypted sync.")
          .foregroundStyle(Theme.secondary)
      } else {
        Toggle(
          "Encrypted sync",
          isOn: Binding(get: { store.settings.isEnabled }, set: { store.send(.enabledToggled($0)) })
        )
        .tint(Theme.accent)

        FieldRow(message: store.serverMessage) {
          LabeledContent("Server") {
            TextField("http://127.0.0.1:8080", text: $store.serverText)
              .keyboardType(.URL)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
              .multilineTextAlignment(.trailing)
              .disabled(store.settings.isEnabled)
              .accessibilityLabel("Server address")
          }
        }
        status
        if store.settings.isEnabled {
          if let date = store.settings.lastSyncedAt {
            LabeledContent(
              "Last sync",
              value: date.formatted(.dateTime.day().month().hour().minute().locale(locale))
            )
          }
          Button("Sync now", systemImage: "arrow.triangle.2.circlepath") { store.send(.syncRequested) }
            .disabled(store.status == .syncing)
        }
      }
    } header: {
      Text("Sync")
    } footer: {
      if !store.account.isSample {
        Text("Expenses are encrypted on this device before they leave it. The server cannot read them.")
      }
    }
  }

  @ViewBuilder private var status: some View {
    switch store.status {
    case .idle:
      if store.settings.isEnabled {
        statusLine(
          store.pendingCount == 0 ? "Up to date" : "\(waiting) waiting to sync",
          symbol: store.pendingCount == 0 ? "checkmark.icloud" : "icloud.and.arrow.up"
        )
      }
    case .syncing:
      HStack(spacing: Theme.Spacing.s) {
        ProgressView()
        Text("Syncing…")
          .foregroundStyle(Theme.secondary)
      }
    case .offline:
      statusLine(
        "The server is out of reach. Changes are saved here and will sync later.",
        symbol: "icloud.slash"
      )
    case .failed(let message):
      FieldMessage(message: message)
    case .emailTaken:
      FieldMessage(
        message: """
          This server already has a different account for \(store.account.email), so nothing was merged. \
          To use that account, sign out here and sign in to it.
          """
      )
      Button("Sign out and sign in") { store.send(.signInAgainButtonTapped) }
    }
  }

  private var waiting: String {
    store.pendingCount == 1 ? "1 change" : "\(store.pendingCount) changes"
  }

  private func statusLine(_ text: String, symbol: String) -> some View {
    Label(text, systemImage: symbol)
      .font(.subheadline)
      .foregroundStyle(Theme.secondary)
  }
}
