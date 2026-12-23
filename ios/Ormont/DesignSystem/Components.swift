import SwiftUI

struct PrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.headline)
      .foregroundStyle(Theme.onAccent)
      .multilineTextAlignment(.center)
      .padding(.vertical, Theme.Spacing.s)
      .frame(maxWidth: .infinity, minHeight: 50)
      .padding(.horizontal, Theme.Spacing.l)
      .background(Theme.accent, in: .rect(cornerRadius: Theme.radius))
      .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
  }
}

struct OutlineButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.headline)
      .foregroundStyle(Theme.ink)
      .multilineTextAlignment(.center)
      .padding(.vertical, Theme.Spacing.s)
      .frame(maxWidth: .infinity, minHeight: 50)
      .padding(.horizontal, Theme.Spacing.l)
      .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
      .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline))
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}

/// The reason a field was refused, shown directly under it.
struct FieldMessage: View {
  let message: String?

  var body: some View {
    if let message {
      Label(message, systemImage: "exclamationmark.circle")
        .font(.footnote)
        .foregroundStyle(Theme.negative)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// A `Form` row that keeps a field and its error together.
struct FieldRow<Field: View>: View {
  let message: String?
  @ViewBuilder let field: Field

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
      field
      FieldMessage(message: message)
    }
  }
}

/// A captioned input outside of a `Form`, with room for its error.
struct LabeledInput<Field: View>: View {
  let label: String
  var message: String?
  @ViewBuilder let field: Field

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
      Text(label)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.secondary)
        .accessibilityHidden(true)
      field
        .accessibilityLabel(label)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: 48)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
        .overlay(
          RoundedRectangle(cornerRadius: Theme.radius)
            .strokeBorder(message == nil ? Theme.hairline : Theme.negative)
        )
      FieldMessage(message: message)
    }
  }
}

struct CategoryBadge: View {
  let category: ExpenseCategory
  @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

  var body: some View {
    Image(systemName: category.symbol)
      .font(.callout)
      .foregroundStyle(category.color.color)
      .frame(width: size, height: size)
      .background(category.color.color.opacity(0.14), in: .circle)
      .accessibilityHidden(true)
  }
}

struct OrmontMark: View {
  @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 96

  var body: some View {
    Image("Mark")
      .resizable()
      .scaledToFit()
      .frame(width: min(size, 160), height: min(size, 160))
      .accessibilityHidden(true)
  }
}

extension View {
  /// The ivory or ink ground that lists and forms sit on.
  func screenBackground() -> some View {
    scrollContentBackground(.hidden)
      .background(Theme.background.ignoresSafeArea())
  }
}
