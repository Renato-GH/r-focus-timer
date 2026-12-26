//
//  TimerTabView.swift
//  FocusTimer
//
//  计时器主界面：竖屏上下排列，横屏 / 宽窗口左右排列，圆环直径随可用空间变化
//

import SwiftUI
import SwiftData

/// 计时器标签页
struct TimerTabView: View {
    @Environment(TimerStore.self) private var store
    /// 整排预设按钮全部可见时的宽度（由 PresetSelectorView 测量）
    @State private var presetRowWidth: CGFloat = 0
    #if os(macOS)
    /// 计时页获得键盘焦点，空格开始 / 暂停
    @FocusState private var keyboardFocused: Bool
    #endif

    private var phase: Phase { store.session.phase }

    private typealias Tokens = DesignTokens.Timer

    var body: some View {
        GeometryReader { proxy in
            let metrics = layoutMetrics(in: proxy.size)
            let diameter = metrics.diameter
            let layout = metrics.sideBySide
                ? AnyLayout(HStackLayout(spacing: DesignTokens.Spacing.xxl))
                : AnyLayout(VStackLayout(spacing: DesignTokens.Spacing.xl))

            ScrollView {
                layout {
                    VStack(spacing: DesignTokens.Spacing.lg) {
                        statusLabel
                        TimerRingView(diameter: diameter)
                            .frame(width: diameter, height: diameter)
                    }

                    VStack(spacing: DesignTokens.Spacing.xl) {
                        ControlButtonsView()
                        PresetSelectorView { presetRowWidth = $0 }
                    }
                }
                .padding(DesignTokens.Spacing.md)
                // 内容不足一屏时居中
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
        .background { backgroundView }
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

    /// 排列方式与圆环直径
    ///
    /// 横向空间充足时左右排列，窗口变窄时先缩小圆环，右侧一列始终放得下整排预设；
    /// 圆环缩到最小仍放不下时改为上下排列（窄窗口、竖屏）。横排时不截断预设，避免最后一个按钮只露出一小条。
    /// 预设多到整排超过 `sideColumnFullRowLimit` 时，右侧列只保证这个宽度，其余预设左右滑动查看。
    private func layoutMetrics(in size: CGSize) -> (sideBySide: Bool, diameter: CGFloat) {
        if size.width > size.height {
            let available = size.width - DesignTokens.Spacing.md * 2 - DesignTokens.Spacing.xxl
            let ringCap = min(size.height * Tokens.ringLandscapeHeightFraction, Tokens.ringMaxDiameter)
            let column = max(min(presetRowWidth, Tokens.sideColumnFullRowLimit), Tokens.sideColumnMinWidth)
            let diameter = max(min(ringCap, available - column), min(ringCap, Tokens.ringMinDiameter))
            if available - diameter >= column {
                return (true, diameter)
            }
        }
        let fitted = min(size.width * Tokens.ringPortraitWidthFraction, size.height * Tokens.ringPortraitHeightFraction)
        return (false, min(max(fitted, Tokens.ringMinDiameter), Tokens.ringMaxDiameter))
    }

    // MARK: - 子视图

    /// 休息阶段铺一层柔和的渐变，工作阶段用系统背景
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
