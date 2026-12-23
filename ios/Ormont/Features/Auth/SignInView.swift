import ComposableArchitecture
import SwiftUI

struct SignInView: View {
  @Bindable var store: StoreOf<SignInFeature>
  @FocusState private var focus: SignInFeature.Field?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Spacing.l) {
        LabeledInput(label: "Email", message: store.messages[.email]) {
          TextField("name@example.com", text: $store.email)
            .textContentType(.username)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .email)
            .submitLabel(.next)
            .onSubmit { focus = .password }
        }
        LabeledInput(label: "Password", message: store.messages[.password]) {
          SecureField("Your password", text: $store.password)
            .textContentType(.password)
            .focused($focus, equals: .password)
            .submitLabel(.go)
            .onSubmit { submit() }
        }

        Toggle("Sync from a server", isOn: $store.isServerShown)
          .font(.subheadline)
          .tint(Theme.accent)
        if store.isServerShown {
          LabeledInput(label: "Server address", message: store.messages[.server]) {
            TextField("http://127.0.0.1:8080", text: $store.server)
              .keyboardType(.URL)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
              .focused($focus, equals: .server)
          }
          Text("Use this for an account created on another device. Your password stays on this one.")
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        }

        FieldMessage(message: store.failure)

        Button {
          submit()
        } label: {
          if store.isWorking {
            ProgressView("Sign in").labelsHidden().tint(Theme.onAccent)
          } else {
            Text("Sign in")
          }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(store.isWorking)
        .accessibilityIdentifier("sign-in-submit")
      }
      .padding(Theme.Spacing.xl)
      .frame(maxWidth: Theme.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .screenBackground()
    .navigationTitle("Sign in")
    .alert($store.scope(state: \.alert, action: \.alert))
  }

  private func submit() {
    focus = nil
    store.send(.submitButtonTapped)
    if let invalid = store.messages.firstInvalid { focus = invalid.field }
  }
}
