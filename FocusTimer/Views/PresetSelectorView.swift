//
//  PresetSelectorView.swift
//  FocusTimer
//
//  预设选择器
//

import SwiftUI
import SwiftData

/// 一排按钮：「循环」固定在最左边，右边的预设可以左右滑动
struct PresetSelectorView: View {
    @Environment(TimerStore.self) private var store
    @Query(sort: \TimerPreset.order) private var presets: [TimerPreset]
    @State private var position = ScrollPosition(idType: UUID.self)

    private var config: SessionConfig { store.session.config }

    private var visiblePresets: [TimerPreset] {
        presets.filter { !$0.isHidden }
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            AutoLoopButton()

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
                .scrollTargetLayout()
                .padding(.vertical, DesignTokens.Spacing.xxs)
                // 计时中不能换预设（运行中的会话只认开始时拷贝的配置）；
                // 只禁用按钮，不禁用外层 ScrollView，否则计时中连左右滑动也会失效
                .disabled(!store.session.isIdle)
            }
            .scrollPosition($position)
            // 选中的按钮会放大一点，左边留出位置；右边一直延伸到窗口 / 屏幕边缘才截断
            .contentMargins(.leading, DesignTokens.Spacing.xxs, for: .scrollContent)
            .contentMargins(.trailing, DesignTokens.Spacing.md, for: .scrollContent)
            .padding(.trailing, -DesignTokens.Spacing.md)
            // 打开页面、窗口变宽变窄、换了预设、预设增删或重排：都保证看得见选中的那个
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in revealSelection() }
            .onChange(of: visiblePresets.map(\.id)) { revealSelection() }
            .onChange(of: config.presetID) {
                withAnimation(.spring(response: DesignTokens.Motion.spring)) { revealSelection() }
            }
        }
        // 预设被编辑 / 删除后与计时器的对齐由 TimerStore.alignConfigIfIdle 负责（启动、回到空闲、PresetService 改动后）
    }

    private func revealSelection() {
        guard let id = config.presetID else { return }
        position.scrollTo(id: id, anchor: .center)
    }
}

// MARK: - 自动循环快捷开关

/// 计时页上的自动循环开关，与设置页绑定同一个设置项
///
/// 闹钟提醒方式下由闹钟上的按钮进入下一阶段，自动循环不生效，开关置灰。
struct AutoLoopButton: View {
    @Bindable private var settings = AppSettingsManager.shared

    private var isAlarmMode: Bool { !settings.engineSettings.autoLoopAvailable }

    var body: some View {
        Toggle("Auto-Loop", isOn: $settings.autoLoop)
            .toggleStyle(LoopToggleStyle())
            .disabled(isAlarmMode)
            .help(isAlarmMode ? "With alarm alerts, the button on the alarm starts the next phase" : "Starts the next phase automatically when one ends")
            .accessibilityHint(isAlarmMode ? "Unavailable with alarm alerts" : "Starts the next phase automatically when one ends")
    }
}

/// 图标 + 「循环」两字，大小和预设按钮一致；开启时用阶段颜色描边、铺底
private struct LoopToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .subheadline) private var minWidth = DesignTokens.Preset.loopMinWidth
    @ScaledMetric(relativeTo: .subheadline) private var minHeight = DesignTokens.Preset.buttonMinHeight

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        let shape = RoundedRectangle(cornerRadius: DesignTokens.Radius.medium)
        Button {
            configuration.isOn.toggle()
        } label: {
            VStack(spacing: DesignTokens.Spacing.xxs) {
                Image(systemName: "arrow.2.circlepath")
                    .font(AppFont.label)
                Text("Loop")
                    .font(AppFont.detail)
            }
            .fontWeight(isOn ? .semibold : .medium)
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .padding(.horizontal, DesignTokens.Spacing.xs)
            .frame(minWidth: minWidth, minHeight: minHeight)
            .background(.tint.opacity(isOn ? DesignTokens.Opacity.halo : 0), in: shape)
            .overlay {
                shape.strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                                   lineWidth: isOn ? DesignTokens.Stroke.emphasis : DesignTokens.Stroke.hairline)
            }
            .opacity(isEnabled ? 1 : DesignTokens.Opacity.dimmed)
            .contentShape(shape)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel { _ in configuration.label }
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - 预设按钮

struct PresetButton: View {
    let preset: TimerPreset
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
        // 字号很大时按钮也大，再放大会被滚动区裁掉边
        .scaleEffect(isSelected && !dynamicTypeSize.isAccessibilitySize ? DesignTokens.Preset.selectedScale : 1)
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
