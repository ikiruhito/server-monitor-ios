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
    @State private var selection: Int = 0

    var body: some View {
        TabView(selection: $selection) {
            OverviewView()
                .tabItem {
                    Label("总览", systemImage: "gauge.with.dots.needle.67percent")
                }
                .tag(0)

            LogsView()
                .tabItem {
                    Label("日志", systemImage: "list.bullet.rectangle.portrait")
                }
                .badge(store.unreadLogCount)
                .tag(1)

            APIView()
                .tabItem {
                    Label("API", systemImage: "cpu")
                }
                .tag(2)

            CompanyView()
                .tabItem {
                    Label("团队", systemImage: "person.3.fill")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
                .tag(4)
        }
        .onChange(of: selection) { _, newValue in
            if newValue == 1 {
                Task {
                    await store.loadLogs()
                    store.markLogsRead()
                }
            }
        }
    }
}
