import ComposableArchitecture
import SwiftUI

struct WelcomeView: View {
  @Bindable var store: StoreOf<AuthFeature>

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        ScrollView {
          VStack(spacing: Theme.Spacing.xl) {
            Spacer(minLength: Theme.Spacing.l)
            VStack(spacing: Theme.Spacing.m) {
              OrmontMark()
              Text("Ormont")
                .font(.display)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
              Text("Know where it goes. Keep it to yourself.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            }
            Spacer(minLength: Theme.Spacing.l)
            actions
          }
          .padding(Theme.Spacing.xl)
          .frame(maxWidth: Theme.readableWidth)
          .frame(maxWidth: .infinity, minHeight: proxy.size.height)
        }
      }
      .screenBackground()
      .navigationDestination(item: $store.scope(state: \.destination?.signUp, action: \.destination.signUp)) {
        SignUpView(store: $0)
      }
      .navigationDestination(item: $store.scope(state: \.destination?.signIn, action: \.destination.signIn)) {
        SignInView(store: $0)
      }
    }
  }

  private var actions: some View {
    VStack(spacing: Theme.Spacing.m) {
      FieldMessage(message: store.failure)
      Button("Create account") { store.send(.createAccountButtonTapped) }
        .buttonStyle(PrimaryButtonStyle())
      Button("Sign in") { store.send(.signInButtonTapped) }
        .buttonStyle(OutlineButtonStyle())
      Button {
        store.send(.exploreSampleButtonTapped)
      } label: {
        Text(store.isStartingSample ? "Preparing the sample…" : "Explore with sample data")
          .font(.subheadline.weight(.semibold))
          .frame(minHeight: 44)
      }
      .disabled(store.isStartingSample)
    }
  }
}
