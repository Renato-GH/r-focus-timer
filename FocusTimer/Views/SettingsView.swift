//
//  SettingsView.swift
//  FocusTimer
//
//  设置界面
//

import SwiftUI
import SwiftData
import UserNotifications

/// 设置视图
struct SettingsView: View {
    @State private var viewModel = SettingsViewModel()
    // 直接绑定设置管理器（单一数据源），修改立即对运行时生效
    @Bindable private var settings = AppSettingsManager.shared
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            Form {
                // 通知设置
                notificationSection
                
                // 计时设置
                timerSection
                
                // 界面设置
                appearanceSection

                // 数据
                dataSection

                // 关于
                aboutSection
            }
            // 分组卡片样式（Mac 上与「系统设置」一致，开关在右侧）
            .formStyle(.grouped)
            .font(AppFont.body)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            // 从系统设置改完权限回来时由 App 级的回前台处理刷新，这里只在打开时刷新一次
            .task {
                await NotificationService.shared.refresh()
            }
            .alert("Reset Settings?", isPresented: $viewModel.showResetConfirmAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    settings.resetToDefaults()
                }
            } message: {
                Text("Are you sure you want to reset all settings? This can’t be undone.")
            }
            .alert("Clear All Focus Records?", isPresented: $viewModel.showClearRecordsAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Clear", role: .destructive) {
                    RecordService(context: modelContext).deleteAll()
                }
            } message: {
                Text("All statistics on this device will be deleted and can’t be recovered. Timer presets and settings aren’t affected.")
            }
        }
    }
    
    // MARK: - 分区视图
    
    /// 通知设置
    private var notificationSection: some View {
        SettingsSection("Notifications") {
            // 通知权限状态
            HStack {
                Label("Notification Permission", systemImage: "bell.badge")
                Spacer()
                if viewModel.hasNotificationPermission {
                    Text("Allowed")
                        .foregroundStyle(.secondary)
                } else if viewModel.notificationStatus == .denied {
                    // 已拒绝时再请求也不会弹窗，引导去系统设置
                    Button("Turn On in Settings") {
                        viewModel.openSystemNotificationSettings()
                    }
                    .font(AppFont.detail)
                    .buttonStyle(.bordered)
                    .settingsButtonSize()
                } else {
                    Button("Turn On") {
                        Task {
                            await viewModel.requestNotificationPermission()
                        }
                    }
                    .font(AppFont.detail)
                    .buttonStyle(.borderedProminent)
                    .settingsButtonSize()
                }
            }
            
            // 启用通知
            Toggle(isOn: $settings.alertEnabled) {
                Label("Enable Notifications", systemImage: "app.badge")
            }
            #if os(iOS)
            // 预约的下一阶段实时活动启动时必带提醒（会点亮屏幕），关闭通知时不预约
            if !settings.alertEnabled {
                Text("When this is off, the Lock Screen card doesn’t move to the next phase during auto-loop. It updates when you open the app.")
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)
            }
            #endif

            #if os(iOS)
            // 到点提醒方式：闹钟需要 AlarmKit 授权，不做无人值守的自动循环
            Picker(selection: alertStyleBinding) {
                ForEach(AlertStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            } label: {
                Label("Alert Style", systemImage: "alarm")
            }
            #endif

            // 声音设置
            Toggle(isOn: $settings.soundEnabled) {
                Label("Sound", systemImage: "speaker.wave.2")
            }

            // 提示音选择（选中即试听）
            if settings.soundEnabled {
                Picker("Completion Sound", selection: $settings.soundType) {
                    ForEach(SoundType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .onChange(of: settings.soundType) {
                    SoundService.shared.playCompletionSound()
                }

                // 测试音效
                Button("Test Sound") {
                    SoundService.shared.playCompletionSound()
                }
                .settingsButtonSize()
            }

            #if os(iOS)
            // 振动设置（Mac 没有触觉反馈，不显示）
            Toggle(isOn: $settings.vibrationEnabled) {
                Label("Vibration", systemImage: "iphone.radiowaves.left.and.right")
            }
            #endif
        }
    }
    
    /// 计时设置
    private var timerSection: some View {
        SettingsSection(LocalizedStringResource("timer.section", defaultValue: "Timer")) {
            // 自动循环
            Toggle(isOn: $settings.autoLoop) {
                Label("Auto-Loop", systemImage: "arrow.2.circlepath")
            }
            .disabled(!settings.engineSettings.autoLoopAvailable)

            // 闹钟提醒下由闹钟上的按钮进入下一阶段，自动循环不生效（与计时页的勾选框一致）
            if !settings.engineSettings.autoLoopAvailable {
                Text("With alarm alerts, the button on the alarm starts the next phase, so auto-loop isn’t available.")
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)
            }

            // 显示秒数
            Toggle(isOn: $settings.showSeconds) {
                Label("Show Seconds", systemImage: "number")
            }
            
            // 预设管理导航
            NavigationLink {
                PresetManagementView()
            } label: {
                Label("Manage Presets", systemImage: "slider.horizontal.3")
            }
        }
    }
    
    /// 外观设置
    private var appearanceSection: some View {
        SettingsSection("Appearance") {
            // 主题选择
            Picker("Theme", selection: $settings.theme) {
                ForEach(AppTheme.allCases, id: \.self) { t in
                    Text(t.displayName).tag(t)
                }
            }
            .pickerStyle(.segmented)

            // 计时界面：圆环或三环万向架
            Picker("Timer Face", selection: $settings.timerFace) {
                ForEach(TimerFace.allCases, id: \.self) { face in
                    Text(face.displayName).tag(face)
                }
            }
            .pickerStyle(.segmented)
        }
    }
    
    /// 数据分区
    private var dataSection: some View {
        SettingsSection("Data") {
            Button(role: .destructive) {
                viewModel.showClearRecordsAlert = true
            } label: {
                Label("Clear All Focus Records", systemImage: "trash")
            }
            .settingsButtonSize()

            Text("Only clears statistics on this device. Timer presets and settings are kept.")
                .font(AppFont.detail)
                .foregroundStyle(.secondary)
        }
    }

    /// 关于分区
    private var aboutSection: some View {
        SettingsSection("About") {
            HStack {
                Label("Version", systemImage: "info.circle")
                Spacer()
                Text(viewModel.appVersion)
                    .foregroundStyle(.secondary)
            }
            
            Button(role: .destructive) {
                viewModel.showResetConfirmAlert = true
            } label: {
                Label("Reset All Settings", systemImage: "arrow.counterclockwise")
            }
            .settingsButtonSize()
        }
    }

    /// 提醒方式：选闹钟时先经过授权
    private var alertStyleBinding: Binding<AlertStyle> {
        Binding(
            get: { settings.alertStyle },
            set: { style in
                Task { await viewModel.selectAlertStyle(style) }
            }
        )
    }
}

// MARK: - 预设管理视图

struct PresetManagementView: View {
    @Query(sort: \TimerPreset.order) private var presets: [TimerPreset]
    @Environment(\.modelContext) private var modelContext
    @State private var newPresetName = ""
    @State private var newWorkSeconds = SessionConfig.fallback.workSeconds
    @State private var newRestSeconds = SessionConfig.fallback.restSeconds
    @State private var editingPreset: TimerPreset?

    private var service: PresetService { PresetService(context: modelContext) }
    private var builtInPresets: [TimerPreset] { presets.filter(\.isBuiltIn) }
    private var customPresets: [TimerPreset] { presets.filter { !$0.isBuiltIn } }

    var body: some View {
        // 与设置页同样的分组表单样式
        Form {
            // 默认预设（只读）
            SettingsSection("Built-In Presets") {
                ForEach(builtInPresets) { preset in
                    PresetRow(preset: preset)
                }
            }

            // 自定义预设
            SettingsSection("Custom Presets") {
                ForEach(customPresets) { preset in
                    PresetRow(preset: preset)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editingPreset = preset
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                service.delete(preset)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            // 全局 tint 跟随阶段颜色，休息阶段会把删除按钮染成绿色
                            .tint(.red)
                        }
                        // Mac 上右键更直观（iOS 长按同样可用）
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") {
                                editingPreset = preset
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                service.delete(preset)
                            }
                        }
                }
                .onMove { from, to in
                    service.moveCustom(customPresets, from: from, to: to)
                }
            }

            // 添加新预设
            SettingsSection("New Preset") {
                TextField("Preset Name", text: $newPresetName)
                PresetDurationFields(workSeconds: $newWorkSeconds, restSeconds: $newRestSeconds)

                Button("Add Preset") {
                    addPreset()
                }
                .disabled(PresetService.normalizedName(newPresetName) == nil)
            }
        }
        .formStyle(.grouped)
        .font(AppFont.body)
        .navigationTitle("Manage Presets")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            EditButton()
        }
        #endif
        .sheet(item: $editingPreset) { preset in
            PresetEditSheet(preset: preset)
        }
    }

    private func addPreset() {
        service.add(name: newPresetName, workSeconds: newWorkSeconds, restSeconds: newRestSeconds)

        // 重置表单
        newPresetName = ""
        newWorkSeconds = SessionConfig.fallback.workSeconds
        newRestSeconds = SessionConfig.fallback.restSeconds
    }
}

// MARK: - 预设时长输入

/// 工作 / 休息时长（分 + 秒步进器），添加页与编辑页共用；对外只读写总秒数
struct PresetDurationFields: View {
    @Binding var workSeconds: Int
    @Binding var restSeconds: Int

    var body: some View {
        steppers(for: .work, total: $workSeconds, maxMinutes: 120)
        steppers(for: .rest, total: $restSeconds, maxMinutes: 60)
    }

    @ViewBuilder
    private func steppers(for phase: Phase, total: Binding<Int>, maxMinutes: Int) -> some View {
        let minutes = Binding(
            get: { total.wrappedValue / 60 },
            set: { total.wrappedValue = $0 * 60 + total.wrappedValue % 60 }
        )
        let seconds = Binding(
            get: { total.wrappedValue % 60 },
            set: { total.wrappedValue = total.wrappedValue / 60 * 60 + $0 }
        )
        let labels: (duration: LocalizedStringKey, seconds: LocalizedStringKey) = switch phase {
        case .work: ("Focus: \(minutes.wrappedValue) min \(seconds.wrappedValue) sec", "Focus seconds")
        case .rest: ("Break: \(minutes.wrappedValue) min \(seconds.wrappedValue) sec", "Break seconds")
        }
        Stepper(labels.duration, value: minutes, in: 1...maxMinutes)
        // 到分钟上限时不再加秒（上限是整分钟）
        if seconds.wrappedValue > 0 || minutes.wrappedValue < maxMinutes {
            Stepper(labels.seconds, value: seconds, in: 0...59)
        }
    }
}

// MARK: - 预设编辑弹窗

struct PresetEditSheet: View {
    let preset: TimerPreset
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var workSeconds = SessionConfig.fallback.workSeconds
    @State private var restSeconds = SessionConfig.fallback.restSeconds

    var body: some View {
        NavigationStack {
            Form {
                TextField("Preset Name", text: $name)
                PresetDurationFields(workSeconds: $workSeconds, restSeconds: $restSeconds)
            }
            .navigationTitle("Edit Preset")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        PresetService(context: modelContext).update(
                            preset,
                            name: name,
                            workSeconds: workSeconds,
                            restSeconds: restSeconds
                        )
                        dismiss()
                    }
                    .disabled(PresetService.normalizedName(name) == nil)
                }
            }
            .onAppear {
                // 从预设载入当前值
                name = preset.name
                workSeconds = preset.workSeconds
                restSeconds = preset.restSeconds
            }
        }
    }
}

// MARK: - 预设行

struct PresetRow: View {
    let preset: TimerPreset
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(preset.displayName)
                    .font(AppFont.body)
                
                Text(preset.detailedDescription)
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            Text(preset.displayText)
                .font(AppFont.label)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
                .padding(.horizontal, DesignTokens.Spacing.xs)
                .padding(.vertical, DesignTokens.Spacing.xxs)
                .background(.cardBackground, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.small))
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
    }
}

// MARK: - 预览

#Preview {
    SettingsView()
        .modelContainer(Persistence.shared.container)
}

// MARK: - 分组

/// 设置页的分组：标题用统一的字号（系统默认的分组标题在 Mac 上只有 11pt）
struct SettingsSection<Content: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringResource, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            Text(title)
                .font(AppFont.sectionHeader)
        }
    }
}

// MARK: - 按钮尺寸

extension View {
    /// Mac 上按钮文字跟随控件尺寸（默认 13pt），设置页的按钮放大一档；开关保持默认尺寸
    func settingsButtonSize() -> some View {
        #if os(macOS)
        controlSize(.large)
        #else
        self
        #endif
    }
}
