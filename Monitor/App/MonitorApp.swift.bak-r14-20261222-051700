import SwiftUI

// MARK: - 入口

@main
@MainActor
struct AllTimeApp: App {
    @StateObject private var store = AppStore.shared
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            SuperAppRootView()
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
            Task {
                await store.notifications.refreshPermission()
                if store.lastRefreshAt != nil {
                    await store.refreshAll()
                }
            }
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
