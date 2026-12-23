import ComposableArchitecture
import SwiftUI

struct SettingsView: View {
  @Bindable var store: StoreOf<SettingsFeature>
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section("Account") {
          LabeledContent("Email", value: store.account.isSample ? "Sample account" : store.account.email)
          LabeledContent("Currency", value: "\(store.account.currency.code) · \(store.account.currency.name)")
        }
        .listRowBackground(Theme.surface)

        SyncSection(store: store.scope(state: \.sync, action: \.sync))
          .listRowBackground(Theme.surface)

        Section {
          Button {
            store.send(.categoriesButtonTapped)
          } label: {
            HStack {
              Label("Categories", systemImage: "square.grid.2x2")
                .foregroundStyle(Theme.ink)
              Spacer()
              Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondary)
                .accessibilityHidden(true)
            }
          }
        }
        .listRowBackground(Theme.surface)

        Section("About") {
          LabeledContent("Version", value: version)
          Text("Know where it goes. Keep it to yourself.")
            .font(.system(.subheadline, design: .serif))
            .foregroundStyle(Theme.secondary)
        }
        .listRowBackground(Theme.surface)

        Section {
          Button(store.account.isSample ? "Leave sample" : "Sign out", role: .destructive) {
            store.send(.signOutButtonTapped)
          }
          .foregroundStyle(Theme.negative)
          .frame(maxWidth: .infinity)
        } footer: {
          Text(
            store.account.isSample
              ? "Sample data is discarded when you leave."
              : "Your expenses stay on this device until you sign in again."
          )
        }
        .listRowBackground(Theme.surface)
      }
      .screenBackground()
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
      .navigationDestination(item: $store.scope(state: \.categories, action: \.categories)) { categories in
        CategoriesView(store: categories)
      }
    }
  }

  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }
}
