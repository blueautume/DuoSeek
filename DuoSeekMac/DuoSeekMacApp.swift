import AppKit
import SwiftUI

@main
struct DuoSeekMacApp: App {
  @State private var store = HotelStore(deferLoading: true)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some Scene {
    WindowGroup("寻朵") {
      MacExploreView(store: store)
        .tint(.blue)
        .overlay {
          if store.catalog == nil && store.loadError == nil {
            ZStack {
              Color(nsColor: .windowBackgroundColor)
              Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().scaledToFit().frame(width: 112, height: 112)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
          }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: store.catalog != nil)
        .task { await store.loadIfNeeded() }
    }
    .defaultSize(width: 1_220, height: 780)
    .windowResizability(.contentMinSize)
    .commands {
      SidebarCommands()
      MacMapCommands()
    }
    Settings {
      MacSettingsView(store: store)
        .frame(width: 460)
        .task { await store.loadIfNeeded() }
    }
  }
}

struct MacMapActions {
  var search: () -> Void
  var zoomIn: () -> Void
  var zoomOut: () -> Void
  var showAll: () -> Void
  var locate: () -> Void
  var nearby: () -> Void
  var toggleInspector: () -> Void
}

private struct MacMapActionsKey: FocusedValueKey {
  typealias Value = MacMapActions
}

extension FocusedValues {
  var macMapActions: MacMapActions? {
    get { self[MacMapActionsKey.self] }
    set { self[MacMapActionsKey.self] = newValue }
  }
}

private struct MacMapCommands: Commands {
  @FocusedValue(\.macMapActions) private var actions

  var body: some Commands {
    CommandMenu("地图") {
      Group {
        Button("搜索地点、酒店或品牌") { actions?.search() }.keyboardShortcut("f")
        Divider()
        Button("放大") { actions?.zoomIn() }.keyboardShortcut("=")
        Button("缩小") { actions?.zoomOut() }.keyboardShortcut("-")
        Button("显示所有酒店") { actions?.showAll() }.keyboardShortcut("0")
        Button("我的位置") { actions?.locate() }.keyboardShortcut("l", modifiers: [.command, .shift])
        Button("附近酒店") { actions?.nearby() }.keyboardShortcut("n", modifiers: [.command, .shift])
        Divider()
        Button("显示／隐藏详细信息") { actions?.toggleInspector() }.keyboardShortcut("i")
      }
      .disabled(actions == nil)
    }
  }
}
