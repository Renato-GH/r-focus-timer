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
            .navigationTitle("设置")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            // 从系统设置改完权限回来时由 App 级的回前台处理刷新，这里只在打开时刷新一次
            .task {
                await NotificationService.shared.refresh()
            }
            .alert("重置确认", isPresented: $viewModel.showResetConfirmAlert) {
                Button("取消", role: .cancel) {}
                Button("重置", role: .destructive) {
                    settings.resetToDefaults()
                }
            } message: {
                Text("确定要重置所有设置吗？此操作不可撤销。")
            }
            .alert("清除所有专注记录？", isPresented: $viewModel.showClearRecordsAlert) {
                Button("取消", role: .cancel) {}
                Button("清除", role: .destructive) {
                    RecordService(context: modelContext).deleteAll()
                }
            } message: {
                Text("本设备上的全部统计数据都会被删除，且不可恢复。计时预设和设置不受影响。")
            }
        }
    }
    
    // MARK: - 分区视图
    
    /// 通知设置
    private var notificationSection: some View {
        SettingsSection("通知") {
            // 通知权限状态
            HStack {
                Label("通知权限", systemImage: "bell.badge")
                Spacer()
                if viewModel.hasNotificationPermission {
                    Text("已开启")
                        .foregroundStyle(.secondary)
                } else if viewModel.notificationStatus == .denied {
                    // 已拒绝时再请求也不会弹窗，引导去系统设置
                    Button("去系统设置开启") {
                        viewModel.openSystemNotificationSettings()
                    }
                    .font(AppFont.detail)
                    .buttonStyle(.bordered)
                    .settingsButtonSize()
                } else {
                    Button("去开启") {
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
                Label("启用通知", systemImage: "app.badge")
            }
            #if os(iOS)
            // 预约的下一阶段实时活动启动时必带提醒（会点亮屏幕），关闭通知时不预约
            if !settings.alertEnabled {
                Text("关闭后，自动循环时锁屏卡片不会自动切换到下一阶段，打开 App 后更新。")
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
                Label("到点提醒", systemImage: "alarm")
            }
            #endif

            // 声音设置
            Toggle(isOn: $settings.soundEnabled) {
                Label("提示音", systemImage: "speaker.wave.2")
            }

            // 提示音选择（选中即试听）
            if settings.soundEnabled {
                Picker("音效类型", selection: $settings.soundType) {
                    ForEach(SoundType.allCases, id: \.self) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .onChange(of: settings.soundType) {
                    SoundService.shared.playCompletionSound()
                }

                // 测试音效
                Button("测试音效") {
                    SoundService.shared.playCompletionSound()
                }
                .settingsButtonSize()
            }

            #if os(iOS)
            // 振动设置（Mac 没有触觉反馈，不显示）
            Toggle(isOn: $settings.vibrationEnabled) {
                Label("振动反馈", systemImage: "iphone.radiowaves.left.and.right")
            }
            #endif
        }
    }
    
    /// 计时设置
    private var timerSection: some View {
        SettingsSection("计时") {
            // 自动循环
            Toggle(isOn: $settings.autoLoop) {
                Label("自动循环", systemImage: "arrow.2.circlepath")
            }
            .disabled(!settings.engineSettings.autoLoopAvailable)

            // 闹钟提醒下由闹钟上的按钮进入下一阶段，自动循环不生效（与计时页的勾选框一致）
            if !settings.engineSettings.autoLoopAvailable {
                Text("闹钟提醒方式下，由闹钟上的按钮进入下一阶段，自动循环不可用。")
                    .font(AppFont.detail)
                    .foregroundStyle(.secondary)
            }

            // 显示秒数
            Toggle(isOn: $settings.showSeconds) {
                Label("显示秒数", systemImage: "number")
            }
            
            // 预设管理导航
            NavigationLink {
                PresetManagementView()
            } label: {
                Label("管理预设", systemImage: "slider.horizontal.3")
            }
        }
    }
    
    /// 外观设置
    private var appearanceSection: some View {
        SettingsSection("外观") {
            // 主题选择
            Picker("主题", selection: $settings.theme) {
                ForEach(AppTheme.allCases, id: \.self) { t in
                    Text(t.displayName).tag(t)
                }
            }
            .pickerStyle(.segmented)
        }
    }
    
    /// 数据分区
    private var dataSection: some View {
        SettingsSection("数据") {
            Button(role: .destructive) {
                viewModel.showClearRecordsAlert = true
            } label: {
                Label("清除所有专注记录", systemImage: "trash")
            }
            .settingsButtonSize()

            Text("只清除本设备的统计数据，计时预设和设置会保留。")
                .font(AppFont.detail)
                .foregroundStyle(.secondary)
        }
    }

    /// 关于分区
    private var aboutSection: some View {
        SettingsSection("关于") {
            HStack {
                Label("版本", systemImage: "info.circle")
                Spacer()
                Text(viewModel.appVersion)
                    .foregroundStyle(.secondary)
            }
            
            Button(role: .destructive) {
                viewModel.showResetConfirmAlert = true
            } label: {
                Label("重置所有设置", systemImage: "arrow.counterclockwise")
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
            SettingsSection("默认预设") {
                ForEach(builtInPresets) { preset in
                    PresetRow(preset: preset)
                }
            }

            // 自定义预设
            SettingsSection("自定义预设") {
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
                                Label("删除", systemImage: "trash")
                            }
                            // 全局 tint 跟随阶段颜色，休息阶段会把删除按钮染成绿色
                            .tint(.red)
                        }
                        // Mac 上右键更直观（iOS 长按同样可用）
                        .contextMenu {
                            Button("编辑", systemImage: "pencil") {
                                editingPreset = preset
                            }
                            Button("删除", systemImage: "trash", role: .destructive) {
                                service.delete(preset)
                            }
                        }
                }
                .onMove { from, to in
                    service.moveCustom(customPresets, from: from, to: to)
                }
            }

            // 添加新预设
            SettingsSection("添加新预设") {
                TextField("预设名称", text: $newPresetName)
                PresetDurationFields(workSeconds: $newWorkSeconds, restSeconds: $newRestSeconds)

                Button("添加预设") {
                    addPreset()
                }
                .disabled(PresetService.normalizedName(newPresetName) == nil)
            }
        }
        .formStyle(.grouped)
        .font(AppFont.body)
        .navigationTitle("管理预设")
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
        steppers("工作", total: $workSeconds, maxMinutes: 120)
        steppers("休息", total: $restSeconds, maxMinutes: 60)
    }

    @ViewBuilder
    private func steppers(_ title: String, total: Binding<Int>, maxMinutes: Int) -> some View {
        let minutes = Binding(
            get: { total.wrappedValue / 60 },
            set: { total.wrappedValue = $0 * 60 + total.wrappedValue % 60 }
        )
        let seconds = Binding(
            get: { total.wrappedValue % 60 },
            set: { total.wrappedValue = total.wrappedValue / 60 * 60 + $0 }
        )
        Stepper("\(title): \(minutes.wrappedValue)分 \(seconds.wrappedValue)秒", value: minutes, in: 1...maxMinutes)
        // 到分钟上限时不再加秒（上限是整分钟）
        if seconds.wrappedValue > 0 || minutes.wrappedValue < maxMinutes {
            Stepper("\(title)秒数", value: seconds, in: 0...59)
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
                TextField("预设名称", text: $name)
                PresetDurationFields(workSeconds: $workSeconds, restSeconds: $restSeconds)
            }
            .navigationTitle("编辑预设")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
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
                Text(preset.name)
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
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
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
