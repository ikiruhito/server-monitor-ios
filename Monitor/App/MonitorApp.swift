import SwiftUI

// MARK: - 入口

@main
@MainActor
struct NekoMoniApp: App {
    @StateObject private var store = AppStore.shared
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .preferredColorScheme(AppearanceMode(rawValue: appearanceRaw)?.colorScheme)
                .onChange(of: scenePhase) { _, phase in handle(phase) }
                .tint(Palette.cyan)
                .task {
                    await store.notifications.refreshPermission()
                    await store.refreshAll(force: true)
                    await store.startAutoRefresh()
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.taskIdentifier)) {
            // 直接取单例，避免在 @Sendable 闭包里捕获 App 结构体
            await AppStore.shared.refreshAll(force: true)
            BackgroundRefresh.schedule()
        }
    }

    @MainActor
    private func handle(_ phase: ScenePhase) {
        switch phase {
        case .active:
            Task { await store.refreshAll() }
            store.startAutoRefresh()
        case .background:
            store.stopAutoRefresh()
            BackgroundRefresh.schedule()
        case .inactive:
            break
        @unknown default:
            break
        }
    }
}

// MARK: - 五栏

struct RootTabView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        TabView(selection: $store.selectedTab) {
            OverviewView()
                .tabItem { Label("总览", systemImage: "gauge.with.dots.needle.67percent") }.tag(0)
            TasksView()
                .tabItem { Label("任务", systemImage: "checklist") }.tag(1)
            CompanyView()
                .tabItem { Label("团队", systemImage: "person.3.fill") }.tag(2)
            ResourceView()
                .tabItem { Label("资源", systemImage: "cpu") }.tag(3)
            EventsView()
                .tabItem { Label("事件", systemImage: "list.bullet.rectangle.portrait") }
                .badge(store.unreadLogCount).tag(4)
        }
        .toolbarBackground(Palette.panel, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .onChange(of: store.selectedTab) { _, newValue in
            if newValue == 4 {
                Task {
                    await store.loadLogs()
                    store.markLogsRead()
                }
            }
        }
    }
}
