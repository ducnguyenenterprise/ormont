import SwiftUI

struct ExpenseRowView: View {
  let expense: Expense
  let category: ExpenseCategory
  let currency: Currency
  /// When rows are not grouped by day, each one says when it was, with the year if that is not today's.
  let dateSeenFrom: Day?

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.locale) private var locale
  @Environment(\.calendar) private var calendar

  var body: some View {
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
      : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))

    layout {
      CategoryBadge(category: category)
      VStack(alignment: .leading, spacing: 2) {
        Text(expense.title)
          .foregroundStyle(Theme.ink)
        Text(detail)
          .font(.footnote)
          .foregroundStyle(Theme.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(Money.format(expense.amountMinor, currency: currency, locale: locale))
        .font(.amount)
        .foregroundStyle(Theme.ink)
    }
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }

  private var detail: String {
    let date = dateSeenFrom.map { today in
      var style = Date.FormatStyle.dateTime.day().month()
      if expense.day.year != today.year { style = style.year() }
      return expense.day.date(in: calendar).formatted(style.locale(locale))
    }
    return [date, category.name, expense.location].compactMap(\.self).joined(separator: " · ")
  }
}

struct DayHeader: View {
  let day: Day
  let today: Day
  let total: Int64
  let currency: Currency

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.locale) private var locale
  @Environment(\.calendar) private var calendar

  var body: some View {
    // Side by side, large text would break the day's name in the middle of a word.
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline))

    layout {
      Text(title)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(Money.format(total, currency: currency, locale: locale))
        .monospacedDigit()
    }
    .foregroundStyle(Theme.secondary)
    .textCase(nil)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  private var title: String {
    if day == today { return "Today" }
    if day == today.adding(.day, -1, calendar: calendar) { return "Yesterday" }
    var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
    if day.year != today.year { style = style.year() }
    return day.date(in: calendar).formatted(style.locale(locale))
  }
}
