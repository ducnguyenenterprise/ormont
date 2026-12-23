import ComposableArchitecture
import SwiftUI

/// Narrower than this the filter sidebar covers the list, as on a large iPhone on its side (956 pt).
private let threeColumnWidth: CGFloat = 1_100

/// A stack of screens on a narrow display; three columns where there is room.
struct MainView: View {
  @Bindable var store: StoreOf<MainFeature>
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.scenePhase) private var scenePhase
  @State private var columns = NavigationSplitViewVisibility.doubleColumn

  var body: some View {
    let expenses = store.scope(state: \.expenses, action: \.expenses)

    Group {
      if sizeClass == .regular {
        NavigationSplitView(columnVisibility: $columns) {
          FilterSidebar(store: expenses)
        } content: {
          ExpenseListView(store: expenses, showsFilterButton: columns != .all, syncNotice: syncNotice)
            .toolbar { settingsItem }
            .navigationSplitViewColumnWidth(min: 320, ideal: 380)
        } detail: {
          ExpenseDetailView(store: expenses, id: store.expenses.selectedID)
        }
        .navigationSplitViewStyle(.balanced)
        // With less width the filters give way to the list and the detail.
        .onGeometryChange(for: Bool.self) {
          $0.size.width >= threeColumnWidth
        } action: { isWide in
          columns = isWide ? .all : .doubleColumn
        }
      } else {
        CompactMainView(store: expenses, syncNotice: syncNotice, toolbar: { settingsItem })
      }
    }
    .sheet(isPresented: $store.isSettingsPresented) {
      SettingsView(store: store.scope(state: \.settings, action: \.settings))
    }
    .alert(
      "Sign out failed",
      isPresented: Binding(get: { store.signOutFailure != nil }, set: { if !$0 { store.signOutFailure = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(store.signOutFailure ?? "")
    }
    .task { await store.send(.task).finish() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { store.send(.becameActive) }
    }
  }

  private var syncNotice: String? {
    store.settings.sync.status == .offline ? "Offline. Changes are saved here and will sync later." : nil
  }

  private var settingsItem: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Button("Settings", systemImage: "gearshape") { store.send(.settingsButtonTapped) }
    }
  }
}

private struct CompactMainView<Toolbar: ToolbarContent>: View {
  @Bindable var store: StoreOf<ExpensesFeature>
  let syncNotice: String?
  @ToolbarContentBuilder let toolbar: Toolbar

  var body: some View {
    NavigationStack {
      ExpenseListView(store: store, showsFilterButton: true, syncNotice: syncNotice)
        .toolbar { toolbar }
        .navigationDestination(item: $store.selectedID) { id in
          ExpenseDetailView(store: store, id: id)
        }
    }
  }
}
