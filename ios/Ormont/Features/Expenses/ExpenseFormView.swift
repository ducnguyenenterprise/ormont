import ComposableArchitecture
import SwiftUI

struct ExpenseFormView: View {
  @Bindable var store: StoreOf<ExpenseFormFeature>

  @Environment(\.openURL) private var openURL
  @FocusState private var focus: ExpenseDraft.Field?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          FieldRow(message: store.messages[.title]) {
            TextField("Title", text: $store.draft.title)
              .focused($focus, equals: .title)
          }
          FieldRow(message: store.messages[.amount]) {
            HStack {
              TextField("Amount", text: $store.draft.amountText)
                .keyboardType(store.account.currency.fractionDigits == 0 ? .numberPad : .decimalPad)
                .font(.amount)
                .focused($focus, equals: .amount)
              Text(store.account.currency.code)
                .foregroundStyle(Theme.secondary)
            }
          }
        }
        .listRowBackground(Theme.surface)

        Section {
          categoryPicker
          FieldRow(message: store.messages[.date]) {
            // A stored day is read back as its noon, which in the morning is still ahead.
            DatePicker(
              "Date",
              selection: $store.draft.date,
              in: ...max(.now, store.draft.date),
              displayedComponents: .date
            )
          }
        }
        .listRowBackground(Theme.surface)

        locationSection

        Section("Notes (optional)") {
          FieldRow(message: store.messages[.notes]) {
            TextField("Anything worth remembering", text: $store.draft.notes, axis: .vertical)
              .lineLimit(3...8)
              .focused($focus, equals: .notes)
              .accessibilityLabel("Notes")
          }
          if store.draft.notes.count > ExpenseDraft.notesLimit - 100 {
            Text("\(store.draft.notes.count) of \(ExpenseDraft.notesLimit)")
              .font(.footnote.monospacedDigit())
              .foregroundStyle(Theme.secondary)
          }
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
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(store.original == nil ? "New expense" : "Edit expense")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { store.send(.cancelButtonTapped) }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            store.send(.saveButtonTapped)
            if let invalid = store.messages.firstInvalid { focus = invalid.field }
          }
          .disabled(store.isSaving)
        }
      }
      .onAppear { if store.original == nil { focus = .title } }
    }
  }

  /// A menu of its own, because a menu-style picker draws the icon against the name.
  private var categoryPicker: some View {
    let selected = store.categories.category(for: store.draft.categoryID)
    return Menu {
      Picker("Category", selection: $store.draft.categoryID) {
        ForEach(store.categories) { category in
          Label(category.name, systemImage: category.symbol).tag(category.id)
        }
      }
    } label: {
      // Large text puts the choice under its caption.
      ViewThatFits(in: .horizontal) {
        HStack {
          Text("Category")
            .foregroundStyle(Theme.ink)
          Spacer()
          value(of: selected)
        }
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
          Text("Category")
            .foregroundStyle(Theme.ink)
          value(of: selected)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .accessibilityLabel("Category")
    .accessibilityValue(selected.name)
  }

  private func value(of category: ExpenseCategory) -> some View {
    HStack(spacing: Theme.Spacing.s) {
      Image(systemName: category.symbol)
      Text(category.name)
      Image(systemName: "chevron.up.chevron.down")
        .font(.footnote)
    }
  }

  private var locationSection: some View {
    Section("Location (optional)") {
      FieldRow(message: store.messages[.location]) {
        TextField("Place", text: $store.draft.location)
          .focused($focus, equals: .location)
      }
      if store.isLocating {
        HStack(spacing: Theme.Spacing.s) {
          ProgressView()
          Text("Finding where you are…")
            .foregroundStyle(Theme.secondary)
        }
      } else {
        Button("Use current location", systemImage: "location") {
          store.send(.useCurrentLocationButtonTapped)
        }
      }
      switch store.locationProblem {
      case .denied:
        FieldMessage(message: "Location access is off. Type a place, or allow it in Settings.")
        Button("Open Settings") {
          openURL(URL(string: UIApplication.openSettingsURLString)!)
        }
      case .unavailable:
        FieldMessage(message: "Your location could not be found. Type a place instead.")
      case nil:
        EmptyView()
      }
    }
    .listRowBackground(Theme.surface)
  }
}
