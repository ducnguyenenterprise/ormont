import ComposableArchitecture
import SwiftUI

struct CategoriesView: View {
  @Bindable var store: StoreOf<CategoriesFeature>

  var body: some View {
    List {
      Section("Yours") {
        if store.library.customCategories.isEmpty {
          Text("Add a category for what the presets do not cover.")
            .foregroundStyle(Theme.secondary)
        }
        ForEach(store.library.customCategories) { category in
          Button {
            store.send(.categoryTapped(category))
          } label: {
            row(category)
          }
          .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
              store.send(.deleteButtonTapped(category))
            }
          }
          .accessibilityHint("Edits the category.")
          .accessibilityIdentifier("category-\(category.name)")
        }
      }
      .listRowBackground(Theme.surface)

      Section {
        ForEach(ExpenseCategory.presets) { row($0) }
      } header: {
        Text("Presets")
      } footer: {
        Text("Presets cannot be changed.")
      }
      .listRowBackground(Theme.surface)

      if let failure = store.failure {
        Section {
          FieldMessage(message: failure)
        }
        .listRowBackground(Theme.surface)
      }
    }
    .screenBackground()
    .navigationTitle("Categories")
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Add category", systemImage: "plus") { store.send(.addButtonTapped) }
      }
    }
    .sheet(item: $store.scope(state: \.form, action: \.form)) { form in
      CategoryFormView(store: form)
    }
    .alert($store.scope(state: \.alert, action: \.alert))
    .task { await store.send(.task).finish() }
  }

  private func row(_ category: ExpenseCategory) -> some View {
    let count = store.state.expenseCount(in: category.id)
    return HStack(spacing: Theme.Spacing.m) {
      CategoryBadge(category: category)
      Text(category.name)
        .foregroundStyle(Theme.ink)
      Spacer()
      Text(count, format: .number)
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(Theme.secondary)
        .accessibilityLabel(count == 1 ? "1 expense" : "\(count) expenses")
    }
    .accessibilityElement(children: .combine)
  }
}
