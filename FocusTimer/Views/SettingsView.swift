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
                timerSection
                appearanceSection
                alertSection
                dataSection
            }
            // 分组卡片样式（Mac 上与「系统设置」一致，开关在右侧）
            .formStyle(.grouped)
            .font(AppFont.body)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #else
            .labelStyle(AlignedLabelStyle())
            #endif
            // 从系统设置改完权限回来时由 App 级的回前台处理刷新，这里只在打开时刷新一次
            .task {
                await NotificationService.shared.refresh()
            }
            .alert("Restore Default Settings?", isPresented: $viewModel.showResetConfirmAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Restore", role: .destructive) {
                    settings.resetToDefaults()
                }
            } message: {
                Text("All settings go back to their defaults. This can’t be undone. Timer presets and focus records aren’t affected.")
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

    /// 计时
    private var timerSection: some View {
        SettingsSection(LocalizedStringResource("timer.section", defaultValue: "Timer")) {
            NavigationLink {
                PresetManagementView()
            } label: {
                Label("Manage Presets", systemImage: "timer")
            }

            Toggle(isOn: $settings.autoLoop) {
                Label("Auto-Loop", systemImage: "arrow.2.circlepath")
            }
            .disabled(!settings.engineSettings.autoLoopAvailable)

            // 闹钟提醒下由闹钟上的按钮进入下一阶段，自动循环不生效（与计时页的「循环」按钮一致）
            if !settings.engineSettings.autoLoopAvailable {
                note("With alarm alerts, the button on the alarm starts the next phase, so auto-loop isn’t available.")
            }

            Toggle(isOn: $settings.showSeconds) {
                Label("Show Seconds", systemImage: "number")
            }
        }
    }

    /// 外观
    private var appearanceSection: some View {
        SettingsSection("Appearance") {
            SegmentedRow("Theme", systemImage: "circle.lefthalf.filled", selection: $settings.theme) {
                ForEach(AppTheme.allCases, id: \.self) { theme in
                    Text(theme.displayName).tag(theme)
                }
            }

            // 计时界面：圆环或三环万向架
            SegmentedRow("Timer Face", systemImage: "gyroscope", selection: $settings.timerFace) {
                ForEach(TimerFace.allCases, id: \.self) { face in
                    Text(face.displayName).tag(face)
                }
            }
        }
    }

    /// 通知和声音
    private var alertSection: some View {
        SettingsSection("Notifications & Sound") {
            Toggle(isOn: $settings.alertEnabled) {
                Label("Notify When Time’s Up", systemImage: "bell.badge")
            }

            if !viewModel.hasNotificationPermission {
                permissionRow
            }

            #if os(iOS)
            // 预约的下一阶段实时活动启动时必带提醒（会点亮屏幕），关闭通知时不预约
            if !settings.alertEnabled {
                note("When this is off, the Lock Screen card doesn’t move to the next phase during auto-loop. It updates when you open the app.")
            }

            // 到点提醒方式：闹钟需要 AlarmKit 授权，不做无人值守的自动循环
            Picker(selection: alertStyleBinding) {
                ForEach(AlertStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            } label: {
                Label("Alert Style", systemImage: "alarm")
            }
            #endif

            Toggle(isOn: $settings.soundEnabled) {
                Label("Sound", systemImage: "speaker.wave.2")
            }

            // 选中即试听，也可以点播放按钮再听一次
            if settings.soundEnabled {
                LabeledContent {
                    HStack(spacing: DesignTokens.Spacing.xs) {
                        Button("Test Sound", systemImage: "play.circle", action: SoundService.shared.playCompletionSound)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .imageScale(.large)
                            .help("Test Sound")
                        Picker("Completion Sound", selection: $settings.soundType) {
                            ForEach(SoundType.allCases, id: \.self) { type in
                                Text(type.displayName).tag(type)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                } label: {
                    Label("Completion Sound", systemImage: "music.note")
                }
                .onChange(of: settings.soundType) {
                    SoundService.shared.playCompletionSound()
                }
            }

            #if os(iOS)
            // Mac 没有触觉反馈，不显示
            Toggle(isOn: $settings.vibrationEnabled) {
                Label("Vibration", systemImage: "iphone.radiowaves.left.and.right")
            }
            #endif
        }
    }

    /// 系统没有授权通知时，在开关下面说明原因并给出下一步
    private var permissionRow: some View {
        HStack {
            if viewModel.notificationStatus == .denied {
                // 已拒绝时再请求也不会弹窗，引导去系统设置
                note("Notifications are turned off in system settings.")
                Spacer()
                Button("Turn On in Settings", action: viewModel.openSystemNotificationSettings)
                    .buttonStyle(.bordered)
            } else {
                note("Notifications aren’t allowed yet.")
                Spacer()
                Button("Turn On") {
                    Task { await viewModel.requestNotificationPermission() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .font(AppFont.detail)
        .settingsButtonSize()
    }

    /// 数据；版本号放在整页最下面
    private var dataSection: some View {
        Section {
            actionRow("Clear All Focus Records…", systemImage: "trash") { viewModel.showClearRecordsAlert = true }
            actionRow("Restore Default Settings…", systemImage: "arrow.counterclockwise") { viewModel.showResetConfirmAlert = true }
        } header: {
            Text("Data")
                .font(AppFont.sectionHeader)
        } footer: {
            Text("\(AppIdentity.name) version \(viewModel.appVersion)")
                .font(AppFont.detail)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, DesignTokens.Spacing.xs)
        }
    }

    /// 点了会先弹确认框的一行
    private func actionRow(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .settingsRowTapArea()
        }
        .buttonStyle(.plain)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(AppFont.detail)
            .foregroundStyle(.secondary)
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

// MARK: - 分段选择的一行

/// 图标、名称在左，分段按钮在右；iOS 的分段样式自己不显示名称，放不下或字号很大时换到下一行
struct SegmentedRow<Value: Hashable, Options: View>: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    @Binding private var selection: Value
    private let options: Options
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ title: LocalizedStringKey, systemImage: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        self.systemImage = systemImage
        _selection = selection
        self.options = options()
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack {
                    label
                    Spacer()
                    picker.fixedSize()
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading) {
            label
            picker
        }
    }

    private var label: some View {
        // 旁白由分段选择自己读名称
        Label(title, systemImage: systemImage)
            .accessibilityHidden(true)
    }

    private var picker: some View {
        Picker(title, selection: $selection) { options }
            .pickerStyle(.segmented)
            .labelsHidden()
    }
}

// MARK: - 按钮尺寸

#if os(macOS)
/// 图标占同样的宽度，后面的文字左边对齐；iPhone 的列表自己会对齐
private struct AlignedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            configuration.icon
                .frame(width: DesignTokens.Window.settingsIconWidth)
            configuration.title
        }
    }
}
#endif

extension View {
    /// Mac 上按钮文字跟随控件尺寸（默认 13pt），设置页的按钮放大一档；开关保持默认尺寸
    func settingsButtonSize() -> some View {
        #if os(macOS)
        controlSize(.large)
        #else
        self
        #endif
    }

    /// 整行都能点
    func settingsRowTapArea() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}
