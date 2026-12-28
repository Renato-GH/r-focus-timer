//
//  FocusTimerApp.swift
//  FocusTimer
//
//  应用入口
//

import SwiftUI
import SwiftData

@main
struct FocusTimerApp: App {
    // MARK: - 属性

    /// App 级计时状态（Intent 也通过 TimerStore.shared 访问同一实例）
    @State private var timerStore: TimerStore
    /// App 级的前后台状态（所有场景合并）：Mac 主窗口关闭、只开菜单栏时也能收到
    @Environment(\.scenePhase) private var scenePhase

    // MARK: - 初始化

    init() {
        // 先设置通知代理，保证前台展示策略与点击回调生效
        NotificationService.shared.activate()
        _timerStore = State(initialValue: TimerStore.shared)
    }

    /// 主窗口（Mac 菜单栏面板里的「打开 R-FocusTimer」用）
    static let mainWindowID = "main"
    /// Mac 设置窗口
    static let settingsWindowID = "settings"

    /// 回前台时：对账补记后台期间结束的阶段（不出声，系统已在真实时刻提醒过）；
    /// 刷新通知 / 闹钟授权（可能刚在系统设置里改过，变化会重排提醒链）；计时已在进行时补问通知权限
    private func becameActive(_ phase: ScenePhase) {
        guard phase == .active else { return }
        #if os(iOS)
        AlarmService.shared.refresh()
        #endif
        timerStore.send(.reconcile)
        Task { await NotificationService.shared.refresh() }
        timerStore.requestAlertPermissionIfStarted()
    }

    // MARK: - 场景

    var body: some Scene {
        #if os(macOS)
        // Mac 主窗口用单实例 Window：菜单栏「打开 R-FocusTimer」对 WindowGroup 调 openWindow 每次都会新开一个窗口，
        // Window 则是把已有窗口带到前面；同时去掉了「新建窗口」⌘N
        Window("R-FocusTimer", id: Self.mainWindowID) {
            MainView()
                .environment(timerStore)
        }
        .modelContainer(Persistence.shared.container)
        .defaultSize(width: DesignTokens.Window.defaultWidth, height: DesignTokens.Window.defaultHeight)
        .commands {
            TimerCommands(store: timerStore)
        }
        .onChange(of: scenePhase) { _, phase in
            becameActive(phase)
        }
        #else
        WindowGroup(id: Self.mainWindowID) {
            MainView()
                .environment(timerStore)
        }
        .modelContainer(Persistence.shared.container)
        .onChange(of: scenePhase) { _, phase in
            becameActive(phase)
        }
        #endif

        #if os(macOS)
        // Mac：设置放在单独的窗口（「R-FocusTimer › 设置…」⌘,），主窗口不再有设置标签页。
        // 不用 Settings 场景：它的窗口固定不能调整大小
        Window("Settings", id: Self.settingsWindowID) {
            SettingsView()
                .frame(minWidth: DesignTokens.Window.minWidth, minHeight: DesignTokens.Window.minHeight)
                .environment(timerStore)
                .preferredColorScheme(AppSettingsManager.shared.theme.colorScheme)
        }
        .modelContainer(Persistence.shared.container)
        .defaultSize(width: DesignTokens.Window.settingsWidth, height: DesignTokens.Window.settingsHeight)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarPanel()
                .environment(timerStore)
                .preferredColorScheme(AppSettingsManager.shared.theme.colorScheme)
        } label: {
            MenuBarLabel()
                .environment(timerStore)
        }
        .menuBarExtraStyle(.window)
        #endif
    }
}
