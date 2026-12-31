//
//  PresetSelectorView.swift
//  FocusTimer
//
//  预设选择器
//

import SwiftUI
import SwiftData

/// 预设选择视图
struct PresetSelectorView: View {
    @Environment(TimerStore.self) private var store
    @Query(sort: \TimerPreset.order) private var presets: [TimerPreset]

    /// 整排预设按钮的实际宽度（全部可见时需要的宽度），供计时页决定何时开始缩小圆环
    var onRowWidthChange: (CGFloat) -> Void = { _ in }

    private var config: SessionConfig { store.session.config }

    private var visiblePresets: [TimerPreset] {
        presets.filter { !$0.isHidden }
    }

    private var selectedPreset: TimerPreset? {
        presets.first { $0.id == config.presetID }
    }

    private var header: some View {
        Text("Timer Presets")
            .font(AppFont.sectionTitle)
            .foregroundStyle(.primary)
    }

    @ViewBuilder
    private var selectedDescription: some View {
        if let selectedPreset {
            Text(selectedPreset.detailedDescription)
                .font(AppFont.detail)
                .foregroundStyle(.secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            // 标题、说明、自动循环都靠左排在一起（宽窗口时不会被推到最右边）；
            // 一行放不下时（窄窗口、大字号）说明换到第二行，自动循环仍紧跟标题
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.xs) {
                    header
                    selectedDescription
                        .fixedSize()
                    AutoLoopToggle()
                        .padding(.leading, DesignTokens.Spacing.sm)
                        .fixedSize()
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
                        header
                        AutoLoopToggle()
                            .fixedSize()
                    }
                    selectedDescription
                        .fixedSize()
                }
                // 特大字号：逐行排，说明可以换行，免得把整页撑得比屏幕宽
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    header
                    AutoLoopToggle()
                    selectedDescription
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignTokens.Spacing.xxs)

            // 预设按钮横向滚动
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    ForEach(visiblePresets) { preset in
                        PresetButton(
                            preset: preset,
                            isSelected: config.presetID == preset.id
                        ) {
                            withAnimation(.spring(response: DesignTokens.Motion.spring)) {
                                store.send(.select(preset.sessionConfig))
                            }
                        }
                    }
                }
                .padding(.vertical, DesignTokens.Spacing.xxs)
                // 计时中不能换预设（运行中的会话只认开始时拷贝的配置）；
                // 只禁用按钮，不禁用外层 ScrollView，否则计时中连左右滑动也会失效
                .disabled(!store.session.isIdle)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    onRowWidthChange(width)
                }
            }
            // 滚动区域延伸到页面边距之外，按钮在窗口 / 屏幕边缘才被截断，不会被边距处的空白挡住
            .contentMargins(.horizontal, DesignTokens.Spacing.md, for: .scrollContent)
            .padding(.horizontal, -DesignTokens.Spacing.md)
        }
        // 预设被编辑 / 删除后与计时器的对齐由 TimerStore.alignConfigIfIdle 负责（启动、回到空闲、PresetService 改动后）
    }
}

// MARK: - 自动循环快捷开关

/// 计时页上的自动循环开关，与设置页绑定同一个设置项
///
/// 闹钟提醒方式下由闹钟上的按钮进入下一阶段，自动循环不生效，开关置灰。
struct AutoLoopToggle: View {
    @Bindable private var settings = AppSettingsManager.shared

    private var isAlarmMode: Bool { !settings.engineSettings.autoLoopAvailable }

    var body: some View {
        Toggle("Auto-Loop", isOn: $settings.autoLoop)
            .font(AppFont.detail)
            .toggleStyle(CheckboxToggleStyle())
        .disabled(isAlarmMode)
        .help(isAlarmMode ? "With alarm alerts, the button on the alarm starts the next phase" : "Starts the next phase automatically when one ends")
        .accessibilityHint(isAlarmMode ? "Unavailable with alarm alerts" : "Starts the next phase automatically when one ends")
    }
}

// MARK: - 勾选框样式

/// 两端统一的勾选框（iOS 没有系统的 .checkbox 样式）：方框 + 文字，点任意处切换
struct CheckboxToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: DesignTokens.Spacing.xs) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .imageScale(.large)
                configuration.label
                    .foregroundStyle(.primary)
            }
            .opacity(isEnabled ? 1 : DesignTokens.Opacity.dimmed)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - 预设按钮

struct PresetButton: View {
    let preset: TimerPreset
    let isSelected: Bool
    let action: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var minWidth = DesignTokens.Preset.buttonMinWidth
    @ScaledMetric(relativeTo: .subheadline) private var minHeight = DesignTokens.Preset.buttonMinHeight

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DesignTokens.Radius.medium)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: DesignTokens.Spacing.xxs) {
                // 预设名称
                Text(preset.displayName)
                    .font(AppFont.label)
                    .fontWeight(isSelected ? .semibold : .medium)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.onAccent) : AnyShapeStyle(.primary))

                // 时间显示
                Text(preset.displayText)
                    .font(AppFont.detail)
                    .fontWeight(.medium)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.onAccent) : AnyShapeStyle(.secondary))
            }
            .padding(.horizontal, DesignTokens.Spacing.xs)
            .frame(minWidth: minWidth, minHeight: minHeight)
            .background {
                if isSelected {
                    shape.fill(LinearGradient(
                        colors: Phase.work.gradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                } else {
                    shape.fill(.cardBackground)
                }
            }
            .overlay {
                shape.stroke(isSelected ? AnyShapeStyle(.clear) : AnyShapeStyle(.quaternary), lineWidth: DesignTokens.Stroke.hairline)
            }
            .shadow(
                color: isSelected ? .workPrimary.opacity(DesignTokens.Opacity.shadow) : .clear,
                radius: isSelected ? DesignTokens.Preset.shadowRadius : 0,
                y: isSelected ? DesignTokens.Preset.shadowY : 0
            )
        }
        .buttonStyle(PressableButtonStyle())
        .scaleEffect(isSelected ? DesignTokens.Preset.selectedScale : 1)
        .animation(.spring(response: DesignTokens.Motion.spring), value: isSelected)
        .accessibilityLabel("\(preset.displayName), \(preset.detailedDescription)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 预览

#Preview {
    PresetSelectorView()
        .environment(TimerStore.shared)
        .modelContainer(Persistence.shared.container)
        .padding()
}
