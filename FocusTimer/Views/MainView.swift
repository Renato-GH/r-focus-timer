//
//  MainView.swift
//  FocusTimer
//
//  应用主界面容器（TabView）
//

import SwiftUI
import SwiftData

/// 主界面
struct MainView: View {
    // MARK: - 状态

    @Environment(TimerStore.self) private var timerStore

    /// 标签页选择（通知代理点击后会切回计时页）
    @Bindable private var router = AppRouter.shared
    /// 设置管理器（驱动主题等全局外观）
    private let settings = AppSettingsManager.shared

    @State private var showStorageFallbackAlert = Persistence.shared.fallbackReason != nil

    // MARK: - 视图

    var body: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Timer", systemImage: "timer", value: AppTab.timer) {
                TimerTabView()
            }

            Tab("Statistics", systemImage: "chart.bar", value: AppTab.statistics) {
                StatisticsContainerView()
            }

            #if !os(macOS)
            // Mac 的设置在单独的「设置」窗口（⌘,）
            Tab("Settings", systemImage: "gear", value: AppTab.settings) {
                SettingsView()
            }
            #endif
        }
        #if os(macOS)
        .frame(minWidth: DesignTokens.Window.minWidth, minHeight: DesignTokens.Window.minHeight)
        #endif
        // 未单独指定字体的文字（设置列表等）用正文字号；macOS 上比系统默认的 13pt 大
        .font(AppFont.body)
        .tint(timerStore.session.phase.themeColor)
        // 应用用户选择的主题（浅色/深色/跟随系统）
        .preferredColorScheme(settings.theme.colorScheme)
        .alert("Data Can’t Be Saved", isPresented: $showStorageFallbackAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The database couldn’t be opened, so temporary storage is in use. Records from this session will be lost when you quit the app.\n\(Persistence.shared.fallbackReason ?? "")")
        }
    }
}

// MARK: - 预览

#Preview {
    MainView()
        .environment(TimerStore.shared)
        .modelContainer(Persistence.shared.container)
}
