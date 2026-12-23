import ComposableArchitecture
import SwiftUI

struct SignUpView: View {
  @Bindable var store: StoreOf<SignUpFeature>
  @FocusState private var focus: SignUpFeature.Field?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Spacing.l) {
        LabeledInput(label: "Email", message: store.messages[.email]) {
          TextField("name@example.com", text: $store.email)
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .email)
            .submitLabel(.next)
            .onSubmit { focus = .password }
        }
        LabeledInput(label: "Password", message: store.messages[.password]) {
          SecureField("At least \(AccountForm.minimumPasswordLength) characters", text: $store.password)
            .textContentType(.newPassword)
            .focused($focus, equals: .password)
            .submitLabel(.next)
            .onSubmit { focus = .confirmation }
        }
        LabeledInput(label: "Password again", message: store.messages[.confirmation]) {
          SecureField("Repeat the password", text: $store.confirmation)
            .textContentType(.newPassword)
            .focused($focus, equals: .confirmation)
            .submitLabel(.join)
            .onSubmit { submit() }
        }
        LabeledInput(label: "Currency") {
          // A menu of its own, because a menu-style picker clips its title at large text sizes.
          Menu {
            Picker("Currency", selection: $store.currency) {
              ForEach(Currency.allCases) { currency in
                Text(title(of: currency)).tag(currency)
              }
            }
          } label: {
            HStack {
              Text(title(of: store.currency))
                .multilineTextAlignment(.leading)
              Spacer()
              Image(systemName: "chevron.up.chevron.down")
                .accessibilityHidden(true)
            }
            .padding(.vertical, Theme.Spacing.s)
          }
          .accessibilityValue(title(of: store.currency))
        }

        Label(
          "There is no password reset. Your password is the only key to your data, and Ormont cannot recover it.",
          systemImage: "key"
        )
        .font(.footnote)
        .foregroundStyle(Theme.secondary)

        FieldMessage(message: store.failure)

        Button {
          submit()
        } label: {
          if store.isWorking {
            ProgressView("Create account").labelsHidden().tint(Theme.onAccent)
          } else {
            Text("Create account")
          }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(store.isWorking)
        .accessibilityIdentifier("sign-up-submit")
      }
      .padding(Theme.Spacing.xl)
      .frame(maxWidth: Theme.readableWidth)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .screenBackground()
    .navigationTitle("Create account")
    // A refusal that only the answer could bring, such as an email already in use.
    .onChange(of: store.isWorking) { focusFirstInvalid() }
  }

  private func submit() {
    focus = nil
    store.send(.submitButtonTapped)
    focusFirstInvalid()
  }

  private func focusFirstInvalid() {
    if let invalid = store.messages.firstInvalid { focus = invalid.field }
  }

  private func title(of currency: Currency) -> String {
    "\(currency.code) · \(currency.name)"
  }
}
