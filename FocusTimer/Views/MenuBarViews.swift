//
//  MenuBarViews.swift
//  FocusTimer
//
//  Mac 菜单栏：图标 + 剩余时间（尽量短，避免被刘海遮挡）与弹出面板；「计时」菜单命令
//

#if os(macOS)
import SwiftUI

// MARK: - 菜单栏标签

/// 空闲时只显示图标；运行 / 暂停时显示 mm:ss
///
/// 运行中用 `.task` 每秒更新一次时间。实测状态栏标签里放 TimelineView 会让状态栏按钮陷入布局死循环（CPU 100%）。
struct MenuBarLabel: View {
    @Environment(TimerStore.self) private var store
    @State private var now = Date.now

    var body: some View {
        let session = store.session
        label(for: session, at: now)
            .task(id: session) {
                now = .now
                guard session.isRunning else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(DesignTokens.Timer.ringRefreshInterval))
                    now = .now
                }
            }
    }

    @ViewBuilder
    private func label(for session: ActiveSession, at date: Date) -> some View {
        let display = TimerDisplay(session: session, at: date)
        let symbol = display.isPaused ? "pause.circle" : display.phase.symbolName
        if display.isIdle {
            Image(systemName: "timer")
                .accessibilityLabel(AppIdentity.name)
        } else {
            let remaining = display.remainingText(at: date)
            // 用 Label 同时显示图标和时间：Text 里插值的 Image 在状态栏不显示（实测）
            Label(remaining, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .monospacedDigit()
                .accessibilityLabel("\(display.statusLine), \(remaining) remaining")
        }
    }
}

// MARK: - 弹出面板

struct MenuBarPanel: View {
    @Environment(TimerStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let session = store.session
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            TimelineView(.periodic(from: .now, by: session.isRunning ? DesignTokens.Timer.ringRefreshInterval : DesignTokens.Timer.idleRefreshInterval)) { context in
                let display = TimerDisplay(session: session, at: context.date)
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    Label(display.phase.displayName, systemImage: display.phase.symbolName)
                        .font(AppFont.sectionTitle)
                        .foregroundStyle(display.phase.themeColor)
                    Text(display.remainingText(at: context.date))
                        .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                    ProgressView(value: display.progress(at: context.date))
                        .tint(display.phase.themeColor)
                    Text(display.statusLine)
                        .font(AppFont.detail)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: DesignTokens.Spacing.xs) {
                Button {
                    store.send(.reset)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .help("Reset")
                .accessibilityLabel("Reset")

                Button {
                    store.performPrimaryAction()
                } label: {
                    Label(store.primaryActionTitle, systemImage: store.primaryActionSymbol)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(session.phase.themeColor)

                Button {
                    store.send(.skip)
                } label: {
                    Image(systemName: "forward.fill")
                }
                .disabled(session.isIdle)
                .help("Skip Current Phase")
                .accessibilityLabel("Skip Current Phase")
            }
            .controlSize(.large)

            Divider()

            HStack {
                Button("Open \(AppIdentity.name)") {
                    openWindow(id: FocusTimerApp.mainWindowID)
                    NSApplication.shared.activate()
                }
                Spacer()
                // 打开后激活 App：否则别的 App 在前台时设置窗口会开在后面，看起来像没反应
                Button {
                    openWindow(id: FocusTimerApp.settingsWindowID)
                    NSApplication.shared.activate()
                } label: {
                    Image(systemName: "gear")
                }
                .help("Settings")
                .accessibilityLabel("Settings")
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("Quit")
                .accessibilityLabel("Quit")
            }
            .buttonStyle(.borderless)
        }
        .padding(DesignTokens.Spacing.md)
        .frame(width: DesignTokens.Glance.menuBarPanelWidth)
    }
}

// MARK: - 菜单命令

/// 「计时」菜单：空格由计时页处理（菜单里的无修饰键快捷键会吞掉文本框里的空格）
struct TimerCommands: Commands {
    let store: TimerStore

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // 设置是普通窗口（见 FocusTimerApp），接管系统的「设置…」菜单项与 ⌘,
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                openWindow(id: FocusTimerApp.settingsWindowID)
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        CommandMenu(Text(LocalizedStringResource("timer.section", defaultValue: "Timer"))) {
            Button("\(store.primaryActionTitle) (Space)") {
                store.performPrimaryAction()
            }
            Button("Skip Current Phase") {
                store.send(.skip)
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(store.session.isIdle)
            Button("Reset") {
                store.send(.reset)
            }
            .keyboardShortcut("r", modifiers: .command)
        }
    }
}
#endif
