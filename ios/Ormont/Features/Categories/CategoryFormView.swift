import ComposableArchitecture
import SwiftUI

struct CategoryFormView: View {
  @Bindable var store: StoreOf<CategoryFormFeature>
  @FocusState private var isNameFocused: Bool

  private let columns = [GridItem(.adaptive(minimum: 52), spacing: Theme.Spacing.m)]

  var body: some View {
    NavigationStack {
      Form {
        Section {
          FieldRow(message: store.message ?? store.failure) {
            TextField("Name", text: $store.name)
              .focused($isNameFocused)
          }
        }
        .listRowBackground(Theme.surface)

        Section("Color") {
          LazyVGrid(columns: columns, spacing: Theme.Spacing.m) {
            ForEach(CategoryColor.allCases, id: \.self) { color in
              choice(isOn: store.color == color, label: color.name) {
                store.color = color
              } content: {
                Circle().fill(color.color).padding(8)
              }
            }
          }
          .padding(.vertical, Theme.Spacing.xs)
        }
        .listRowBackground(Theme.surface)

        Section("Symbol") {
          LazyVGrid(columns: columns, spacing: Theme.Spacing.m) {
            ForEach(ExpenseCategory.symbolChoices, id: \.self) { symbol in
              choice(isOn: store.symbol == symbol, label: symbol.replacingOccurrences(of: ".", with: " ")) {
                store.symbol = symbol
              } content: {
                Image(systemName: symbol)
                  .font(.title3)
                  .foregroundStyle(store.color.color)
              }
            }
          }
          .padding(.vertical, Theme.Spacing.xs)
        }
        .listRowBackground(Theme.surface)
      }
      .screenBackground()
      .navigationTitle(store.isNew ? "New category" : "Edit category")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { store.send(.cancelButtonTapped) }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { store.send(.saveButtonTapped) }
        }
      }
      .onAppear { isNameFocused = store.isNew }
    }
  }

  private func choice(
    isOn: Bool,
    label: String,
    action: @escaping () -> Void,
    @ViewBuilder content: () -> some View
  ) -> some View {
    Button(action: action) {
      content()
        .frame(width: 48, height: 48)
        .overlay(Circle().strokeBorder(isOn ? Theme.ink : Theme.hairline, lineWidth: isOn ? 2 : 1))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}
