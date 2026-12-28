//
//  ControlButtonsView.swift
//  FocusTimer
//
//  计时器控制按钮
//

import SwiftUI

/// 控制按钮视图
struct ControlButtonsView: View {
    @Environment(TimerStore.self) private var store

    private var session: ActiveSession { store.session }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.xxl) {
            // 重置按钮
            ControlButton(icon: "arrow.counterclockwise", label: "Reset") {
                store.send(.reset)
            }

            // 开始/暂停按钮（主按钮）
            MainControlButton(
                isRunning: session.isRunning,
                label: store.primaryActionTitle,
                color: session.phase.themeColor,
                action: store.performPrimaryAction
            )

            // 跳过按钮
            ControlButton(icon: "forward.fill", label: "Skip Current Phase") {
                store.send(.skip)
            }
            .disabled(session.isIdle)
        }
        // 纯图标按钮横向排成一行，超大字号时不再继续放大（长按可用放大显示查看）
        .dynamicTypeSize(...DesignTokens.Control.maxDynamicTypeSize)
    }
}

// MARK: - 控制按钮

struct ControlButton: View {
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    @ScaledMetric(relativeTo: .title2) private var diameter = DesignTokens.Control.secondaryDiameter

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title2.weight(.semibold))
                .frame(width: diameter, height: diameter)
                .foregroundStyle(.secondary)
                .background(.secondary.opacity(DesignTokens.Opacity.faint), in: Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer()
    }
}

// MARK: - 主控制按钮

struct MainControlButton: View {
    let isRunning: Bool
    let label: String
    let color: Color
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var diameter = DesignTokens.Control.mainDiameter
    @ScaledMetric(relativeTo: .largeTitle) private var haloDiameter = DesignTokens.Control.mainHaloDiameter

    private typealias Tokens = DesignTokens.Control

    var body: some View {
        Button(action: action) {
            ZStack {
                // 外圈光晕（运行中放大，只在切换时做一次动画；持续呼吸动画会让 Mac 主窗口常驻约 34% CPU）
                Circle()
                    .fill(color.opacity(DesignTokens.Opacity.halo))
                    .frame(width: haloDiameter, height: haloDiameter)
                    .scaleEffect(isRunning && !reduceMotion ? Tokens.haloScale : 1)
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: DesignTokens.Motion.halo),
                        value: isRunning
                    )

                // 主按钮
                Circle()
                    .fill(color)
                    .frame(width: diameter, height: diameter)
                    .shadow(color: color.opacity(DesignTokens.Opacity.strongShadow), radius: Tokens.shadowRadius, y: Tokens.shadowY)

                // 图标
                Image(systemName: isRunning ? "pause.fill" : "play.fill")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.onAccent)
                    .offset(x: isRunning ? 0 : Tokens.playIconOffset)
            }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer()
    }
}

// MARK: - 预览

#Preview {
    ControlButtonsView()
        .environment(TimerStore.shared)
        .padding()
}
