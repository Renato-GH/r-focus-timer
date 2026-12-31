//
//  TimerTabView.swift
//  FocusTimer
//
//  计时器主界面：圆环或三环、控制按钮、预设，排列见 TimerPageLayout
//

import SwiftUI
import SwiftData

/// 计时器标签页
struct TimerTabView: View {
    @Environment(TimerStore.self) private var store
    /// 三环的场景加载不了，这次运行改用圆环
    @State private var gimbalFailed = false
    #if os(macOS)
    /// 计时页获得键盘焦点，空格开始 / 暂停
    @FocusState private var keyboardFocused: Bool
    #endif

    private let settings = AppSettingsManager.shared

    private var phase: Phase { store.session.phase }
    private var face: TimerFace { gimbalFailed ? .ring : settings.timerFace }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                TimerPageLayout(face: face, viewport: proxy.size) {
                    switch face {
                    case .ring:
                        statusLabel
                        TimerRingView()
                    case .gimbal:
                        GimbalStatusRow(session: store.session)
                        GimbalTimerView(store: store) { gimbalFailed = true }
                    }
                    ControlButtonsView()
                    PresetSelectorView()
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { backgroundView }
        // 重新选一次就再试
        .onChange(of: settings.timerFace) { gimbalFailed = false }
        #if os(macOS)
        // 空格开始 / 暂停：放在计时页而不是菜单快捷键，避免设置窗口的文本框里打不出空格
        .focusable()
        .focusEffectDisabled()
        .focused($keyboardFocused)
        .onKeyPress(.space) {
            store.performPrimaryAction()
            return .handled
        }
        .onAppear { keyboardFocused = true }
        #endif
    }

    // MARK: - 子视图

    /// 休息阶段铺一层柔和的渐变，专注阶段用系统背景
    private var backgroundView: some View {
        LinearGradient(
            colors: Phase.rest.gradientColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .opacity(phase == .rest ? DesignTokens.Opacity.track : 0)
        .animation(.easeInOut(duration: DesignTokens.Motion.phaseChange), value: phase)
        .ignoresSafeArea()
    }

    private var statusLabel: some View {
        Text(phase.displayName)
            .font(.title2)
            .fontWeight(.semibold)
            .foregroundStyle(phase.themeColor)
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, DesignTokens.Spacing.xs)
            .background(phase.themeColor.opacity(DesignTokens.Opacity.faint), in: Capsule())
    }
}

// MARK: - 预览

#Preview {
    TimerTabView()
        .environment(TimerStore.shared)
        .modelContainer(Persistence.shared.container)
}

#Preview("横屏", traits: .landscapeLeft) {
    TimerTabView()
        .environment(TimerStore.shared)
        .modelContainer(Persistence.shared.container)
}
