import SwiftUI

/// The month's total and where it went.
struct MonthSummaryView: View {
  let summary: MonthSummary
  let month: Day
  let categories: [ExpenseCategory]
  let currency: Currency

  @Environment(\.locale) private var locale
  @Environment(\.calendar) private var calendar

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
      VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
        Text("Spent in \(month.date(in: calendar).formatted(.dateTime.month(.wide).locale(locale)))")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.secondary)
        Text(format(summary.totalMinor))
          .font(.heroAmount)
          .foregroundStyle(Theme.ink)
          .contentTransition(.numericText())
          .accessibilityIdentifier("month-total")
      }
      .accessibilityElement(children: .combine)

      if !summary.categories.isEmpty {
        ProportionBar(summary: summary, categories: categories)
        ScrollView(.horizontal) {
          HStack(spacing: Theme.Spacing.s) {
            ForEach(summary.categories) { total in
              chip(categories.category(for: total.categoryID), total: total.totalMinor)
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func chip(_ category: ExpenseCategory, total: Int64) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: Theme.Spacing.xs) {
        Image(systemName: category.symbol)
          .foregroundStyle(category.color.color)
          .accessibilityHidden(true)
        Text(category.name)
          .foregroundStyle(Theme.secondary)
      }
      .font(.caption)
      Text(format(total))
        .font(.amount)
        .foregroundStyle(Theme.ink)
    }
    .padding(.horizontal, Theme.Spacing.m)
    .padding(.vertical, Theme.Spacing.s)
    .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
    .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline))
    .accessibilityElement(children: .combine)
  }

  private func format(_ minorUnits: Int64) -> String {
    Money.format(minorUnits, currency: currency, locale: locale)
  }
}

/// Each category's share of the month, largest first. The chips below carry the same figures as text.
private struct ProportionBar: View {
  let summary: MonthSummary
  let categories: [ExpenseCategory]

  var body: some View {
    GeometryReader { proxy in
      let gaps = CGFloat(summary.categories.count - 1) * 2
      HStack(spacing: 2) {
        ForEach(summary.categories) { total in
          categories.category(for: total.categoryID).color.color
            .frame(width: max(0, proxy.size.width - gaps) * Double(total.totalMinor) / Double(summary.totalMinor))
        }
      }
    }
    .frame(height: 6)
    .clipShape(.capsule)
    .accessibilityHidden(true)
  }
}
