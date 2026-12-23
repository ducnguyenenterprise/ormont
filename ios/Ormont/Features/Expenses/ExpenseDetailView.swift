import ComposableArchitecture
import SwiftUI

struct ExpenseDetailView: View {
  let store: StoreOf<ExpensesFeature>
  let id: Expense.ID?

  @Environment(\.locale) private var locale
  @Environment(\.calendar) private var calendar

  var body: some View {
    Group {
      if let expense {
        detail(expense)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button("Edit") { store.send(.editButtonTapped(expense.id)) }
            }
          }
      } else {
        ContentUnavailableView(
          "No expense selected",
          systemImage: "doc.text",
          description: Text("Choose one from the list to see it here.")
        )
      }
    }
    .screenBackground()
    .navigationBarTitleDisplayMode(.inline)
  }

  /// A just deleted expense stays readable while its screen is leaving.
  private var expense: Expense? {
    store.library.expenses.first { $0.id == id } ?? (store.deleted?.id == id ? store.deleted : nil)
  }

  private func detail(_ expense: Expense) -> some View {
    let category = store.library.categories.category(for: expense.categoryID)
    return ScrollView {
      VStack(spacing: Theme.Spacing.xl) {
        VStack(spacing: Theme.Spacing.s) {
          CategoryBadge(category: category)
          Text(Money.format(expense.amountMinor, currency: store.account.currency, locale: locale))
            .font(.heroAmount)
            .foregroundStyle(Theme.ink)
          Text(expense.title)
            .font(.heading)
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)

        VStack(spacing: 0) {
          field("Category", category.name)
          Divider().overlay(Theme.hairline)
          field(
            "Date",
            expense.day.date(in: calendar)
              .formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(locale))
          )
          if let location = expense.location {
            Divider().overlay(Theme.hairline)
            field("Location", location)
          }
          if let notes = expense.notes {
            Divider().overlay(Theme.hairline)
            field("Notes", notes)
          }
        }
        .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline))

        Button("Delete expense", systemImage: "trash", role: .destructive) {
          store.send(.deleteButtonTapped(expense.id), animation: .default)
        }
        .foregroundStyle(Theme.negative)
        .frame(minHeight: 44)
      }
      .padding(Theme.Spacing.xl)
      .frame(maxWidth: Theme.readableWidth)
      .frame(maxWidth: .infinity)
    }
  }

  private func field(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
      Text(label)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.secondary)
      Text(value)
        .foregroundStyle(Theme.ink)
        .textSelection(.enabled)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(Theme.Spacing.l)
    .accessibilityElement(children: .combine)
  }
}
