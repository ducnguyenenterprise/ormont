import ComposableArchitecture
import SwiftUI

/// The period and category filters. A sheet on a narrow display, the sidebar on a wide one.
struct FilterList: View {
  @Bindable var store: StoreOf<ExpensesFeature>

  @Environment(\.calendar) private var calendar

  var body: some View {
    List {
      Section("Period") {
        ForEach(ExpenseQuery.Period.allCases, id: \.self) { period in
          choice(period.title, isOn: store.query.period == period) {
            store.query.period = period
          }
        }
        if store.query.period == .custom {
          DatePicker(
            "From",
            selection: date($store.query.customStart),
            in: ...store.query.customEnd.date(in: calendar),
            displayedComponents: .date
          )
          DatePicker(
            "To",
            selection: date($store.query.customEnd),
            in: store.query.customStart.date(in: calendar)...,
            displayedComponents: .date
          )
        }
      }
      .listRowBackground(Theme.surface)

      Section("Categories") {
        ForEach(store.library.categories) { category in
          let isOn = store.query.categoryIDs.contains(category.id)
          Button {
            store.send(.categoryFilterToggled(category.id))
          } label: {
            HStack(spacing: Theme.Spacing.m) {
              CategoryBadge(category: category)
              Text(category.name)
                .foregroundStyle(Theme.ink)
              Spacer()
              if isOn { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
            }
          }
          .accessibilityAddTraits(isOn ? .isSelected : [])
          .accessibilityIdentifier("filter-\(category.name)")
        }
      }
      .listRowBackground(Theme.surface)

      if store.query.activeFilterCount > 0 {
        Section {
          Button("Clear filters") { store.send(.clearFiltersButtonTapped) }
        }
        .listRowBackground(Theme.surface)
      }
    }
    // The sidebar would otherwise draw its rows edge to edge, unlike every other list.
    .listStyle(.insetGrouped)
    .screenBackground()
  }

  private func choice(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack {
        Text(title)
          .foregroundStyle(Theme.ink)
        Spacer()
        if isOn { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
      }
    }
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  private func date(_ day: Binding<Day>) -> Binding<Date> {
    Binding(
      get: { day.wrappedValue.date(in: calendar) },
      set: { day.wrappedValue = Day($0, calendar: calendar) }
    )
  }
}

struct FilterSidebar: View {
  let store: StoreOf<ExpensesFeature>

  var body: some View {
    FilterList(store: store)
      .navigationTitle("Ormont")
      .safeAreaInset(edge: .bottom, spacing: 0) {
        VStack(spacing: Theme.Spacing.s) {
          Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
          Button("Manage categories", systemImage: "square.grid.2x2") {
            store.send(.manageCategoriesButtonTapped)
          }
          .frame(minHeight: 44)
        }
        .padding(.bottom, Theme.Spacing.s)
        .background(Theme.background)
      }
  }
}
