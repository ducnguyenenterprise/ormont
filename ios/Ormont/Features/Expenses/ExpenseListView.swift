import ComposableArchitecture
import SwiftUI

struct ExpenseListView: View {
  @Bindable var store: StoreOf<ExpensesFeature>
  /// Where filters are not permanently on screen.
  let showsFilterButton: Bool
  /// Shown quietly above the list when sync cannot reach the server.
  let syncNotice: String?

  var body: some View {
    content
      .screenBackground()
      .navigationTitle("Expenses")
      .searchable(text: $store.query.search, prompt: "Title, notes or place")
      .toolbar { toolbar }
      .safeAreaInset(edge: .bottom) { undoBar }
      .sheet(item: $store.scope(state: \.destination?.form, action: \.destination.form)) { form in
        ExpenseFormView(store: form)
      }
      .sheet(item: $store.scope(state: \.destination?.categories, action: \.destination.categories)) { categories in
        NavigationStack {
          CategoriesView(store: categories)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button("Done") { store.send(.destination(.dismiss)) }
              }
            }
        }
      }
      .sheet(isPresented: $store.isFilterPresented) {
        NavigationStack {
          FilterList(store: store)
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .confirmationAction) {
                Button("Done") { store.isFilterPresented = false }
              }
            }
        }
      }
      .alert(
        "Not saved",
        isPresented: Binding(get: { store.failure != nil }, set: { if !$0 { store.failure = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(store.failure ?? "")
      }
  }

  @ViewBuilder private var content: some View {
    switch store.load {
    case .loading:
      ProgressView("Loading expenses…")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let message):
      ContentUnavailableView {
        Label {
          // Wraps instead of trailing off at large text sizes.
          Text("Expenses could not be loaded")
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "exclamationmark.triangle")
        }
      } description: {
        Text(message)
      } actions: {
        Button {
          store.send(.retryButtonTapped)
        } label: {
          Text("Try again")
            .foregroundStyle(Theme.onAccent)
        }
        .buttonStyle(.borderedProminent)
      }
    case .loaded:
      if store.library.expenses.isEmpty {
        ContentUnavailableView {
          Label("No expenses yet", systemImage: "square.and.pencil")
        } description: {
          Text("Record what you spend and this month takes shape here.")
          if let syncNotice { Text(syncNotice) }
        } actions: {
          Button {
            store.send(.addButtonTapped)
          } label: {
            Text("Add your first expense")
              .foregroundStyle(Theme.onAccent)
          }
          .buttonStyle(.borderedProminent)
        }
      } else {
        list
      }
    }
  }

  private var list: some View {
    let sections = store.sections
    return List {
      Section {
        if let syncNotice {
          Label(syncNotice, systemImage: "icloud.slash")
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        }
        // With nothing to list, the summary would push the way out of that state off screen.
        if !sections.isEmpty {
          MonthSummaryView(
            summary: store.summary,
            month: store.today,
            categories: store.library.categories,
            currency: store.account.currency
          )
        }
      }
      .listRowBackground(Color.clear)
      .listRowSeparator(.hidden)

      if sections.isEmpty {
        Section {
          ContentUnavailableView {
            Label("No matches", systemImage: "magnifyingglass")
          } description: {
            Text("Nothing fits this search and these filters.")
          } actions: {
            Button("Clear search and filters") { store.send(.clearFiltersButtonTapped) }
          }
        }
        .listRowBackground(Color.clear)
      }

      ForEach(sections) { section in
        Section {
          ForEach(section.expenses) { expense in
            row(expense, showsDate: section.day == nil)
          }
        } header: {
          if let day = section.day {
            DayHeader(day: day, today: store.today, total: section.totalMinor, currency: store.account.currency)
          } else {
            Text(store.query.sort.title)
          }
        }
      }
    }
    .listStyle(.insetGrouped)
    .refreshable { await store.send(.refreshPulled).finish() }
  }

  private func row(_ expense: Expense, showsDate: Bool) -> some View {
    Button {
      store.selectedID = expense.id
    } label: {
      ExpenseRowView(
        expense: expense,
        category: store.library.categories.category(for: expense.categoryID),
        currency: store.account.currency,
        dateSeenFrom: showsDate ? store.today : nil
      )
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("expense-row")
    .listRowBackground(store.selectedID == expense.id ? Theme.accent.opacity(0.14) : Theme.surface)
    .listRowSeparatorTint(Theme.hairline)
    .accessibilityAddTraits(store.selectedID == expense.id ? .isSelected : [])
    .swipeActions(edge: .trailing) {
      Button("Delete", systemImage: "trash", role: .destructive) {
        store.send(.deleteButtonTapped(expense.id), animation: .default)
      }
      Button("Edit", systemImage: "pencil") { store.send(.editButtonTapped(expense.id)) }
        .tint(Theme.swipeAction)
    }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItemGroup(placement: .topBarTrailing) {
      Menu("Sort", systemImage: "arrow.up.arrow.down") {
        Picker("Sort", selection: $store.query.sort) {
          ForEach(ExpenseQuery.Sort.allCases, id: \.self) { sort in
            Text(sort.title).tag(sort)
          }
        }
      }
      if showsFilterButton {
        Button(
          "Filter",
          systemImage: store.query.activeFilterCount == 0
            ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
        ) {
          store.send(.filterButtonTapped)
        }
        .accessibilityValue(store.query.activeFilterCount == 0 ? "Off" : "On")
      }
      Button("Add expense", systemImage: "plus") { store.send(.addButtonTapped) }
    }
  }

  @ViewBuilder private var undoBar: some View {
    if let deleted = store.deleted {
      HStack(spacing: Theme.Spacing.m) {
        Text("Deleted “\(deleted.title)”")
        Spacer()
        Button("Undo") { store.send(.undoButtonTapped, animation: .default) }
          .fontWeight(.semibold)
          .frame(minWidth: 44, minHeight: 44)
      }
      .font(.subheadline)
      .foregroundStyle(Theme.ink)
      .padding(.horizontal, Theme.Spacing.l)
      .padding(.vertical, Theme.Spacing.xs)
      .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
      .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline))
      .padding(.horizontal, Theme.Spacing.l)
      .padding(.bottom, Theme.Spacing.s)
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
  }
}
