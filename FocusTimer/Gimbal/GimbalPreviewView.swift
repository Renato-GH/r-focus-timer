//
//  GimbalPreviewView.swift
//  FocusTimer
//
//  三环万向架的调试预览页，只在 Debug 构建里有：Mac 从「Debug」菜单打开，
//  两个平台都能用启动参数 -GimbalPreview YES 直接进。
//
//  其他启动参数（性能测量用）：-GimbalSource demo|idle|focus|paused|rest|ring，-GimbalFPS 60|30，
//  -GimbalPosition 秒，-GimbalAppearance dark|light，-GimbalControls NO
//

#if DEBUG
import SwiftUI
import os

struct GimbalPreviewView: View {
    static let windowID = "gimbal-preview"
    /// 启动参数要求直接打开
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "GimbalPreview") }

    @State private var model = GimbalPreviewModel()
    @State private var appearance = UserDefaults.standard.string(forKey: "GimbalAppearance") == "light" ? ColorScheme.light : .dark
    @State private var reading = GimbalMeter.Reading()
    @State private var isVisible = true
    private let showsControls = UserDefaults.standard.object(forKey: "GimbalControls") == nil || UserDefaults.standard.bool(forKey: "GimbalControls")

    private typealias Tokens = DesignTokens.Gimbal.Display

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.md) {
            face
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: Tokens.previewSide, maxHeight: Tokens.previewSide)
            if model.source != .ring {
                // 每秒才变一次的数字，不跟着每帧刷新
                TimelineView(.periodic(from: .now, by: model.isMoving && isVisible ? Tokens.clockInterval : DesignTokens.Timer.idleRefreshInterval)) { _ in
                    Text(verbatim: model.clock(at: CACurrentMediaTime()))
                        .font(.system(size: Tokens.digits, weight: .light, design: .rounded))
                        .monospacedDigit()
                }
            }
            if showsControls { controls }
        }
        .padding(DesignTokens.Spacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appearance == .dark ? Color.black : .white)
        .environment(\.colorScheme, appearance)
        .onDisappear(perform: allowIdleSleep)
        .task {
            #if os(iOS)
            // 长时间测量时不能自动锁屏，离开预览页时恢复
            UIApplication.shared.isIdleTimerDisabled = true
            UIDevice.current.isBatteryMonitoringEnabled = true
            #endif
            var last = (usage: GimbalMeter.usage(), time: CACurrentMediaTime())
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Tokens.meterInterval))
                let value = GimbalMeter.shared.read()
                let now = (usage: GimbalMeter.usage(), time: CACurrentMediaTime())
                let cpu = (now.usage.cpuSeconds - last.usage.cpuSeconds) / (now.time - last.time) * 100
                last = now
                Logger.focusTimer("gimbal").notice("""
                    meter fps=\(value.framesPerSecond, format: .fixed(precision: 1)) drawn=\(value.drawn) late=\(value.late) \
                    encode=\(value.averageEncode, format: .fixed(precision: 2))ms worst=\(value.worstEncode, format: .fixed(precision: 2))ms \
                    gap=\(value.worstInterval, format: .fixed(precision: 1))ms cpu=\(cpu, format: .fixed(precision: 1))% \
                    memory=\(now.usage.megabytes, format: .fixed(precision: 1))MB thermal=\(ProcessInfo.processInfo.thermalState.rawValue) \(Self.power)
                    """)
                if showsControls { reading = value }
            }
        }
    }

    /// 电量和是否在充电（只有 iPhone）
    private static var power: String {
        #if os(iOS)
        "battery=\(Int((UIDevice.current.batteryLevel * 100).rounded())) charging=\(UIDevice.current.batteryState != .unplugged)"
        #else
        ""
        #endif
    }

    private func allowIdleSleep() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        #endif
    }

    @ViewBuilder private var face: some View {
        if model.source == .ring {
            GeometryReader { proxy in
                TimerRingView(diameter: proxy.size.width)
            }
            .environment(model.ringStore)
        } else {
            GimbalView(framesPerSecond: model.framesPerSecond, revision: model.revision,
                       onVisibilityChange: { isVisible = $0 }, isMoving: { [model] _ in model.isMoving }) { [model] time in
                model.frame(at: time)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            Picker(selection: $model.source) {
                ForEach(GimbalPreviewModel.Source.allCases) { Text(verbatim: $0.rawValue).tag($0) }
            } label: { Text(verbatim: "State") }
            .pickerStyle(.segmented)

            if model.source == .demo {
                Picker(selection: Binding(get: { GimbalDemoTimeline.Chapter.unfold }, set: { model.jump(to: $0) })) {
                    ForEach(GimbalDemoTimeline.Chapter.allCases) { Text(verbatim: $0.rawValue).tag($0) }
                } label: { Text(verbatim: "Jump to") }
            }

            // 拖动时间；播放时滑块每秒跟上一次
            TimelineView(.periodic(from: .now, by: model.isMoving && isVisible ? DesignTokens.Timer.ringRefreshInterval : DesignTokens.Timer.idleRefreshInterval)) { _ in
                Slider(value: Binding(get: { model.position(at: CACurrentMediaTime()) }, set: { model.seek(to: $0) }), in: 0...model.duration)
            }

            HStack {
                Button { model.isPlaying.toggle() } label: { Text(verbatim: model.isPlaying ? "Stop" : "Play") }
                Picker(selection: $model.rate) {
                    ForEach([1.0, 4, 20, 60], id: \.self) { Text(verbatim: "\(Int($0))×").tag($0) }
                } label: { Text(verbatim: "Speed") }
                Picker(selection: $model.framesPerSecond) {
                    ForEach([60, 30], id: \.self) { Text(verbatim: "\($0) fps").tag($0) }
                } label: { Text(verbatim: "Rate") }
                Picker(selection: $appearance) {
                    Text(verbatim: "Dark").tag(ColorScheme.dark)
                    Text(verbatim: "Light").tag(ColorScheme.light)
                } label: { Text(verbatim: "Look") }
            }
            .labelsHidden()

            Text(verbatim: String(format: "%.1f fps · late %d · main thread %.2f ms (max %.2f)",
                                  reading.framesPerSecond, reading.late, reading.averageEncode, reading.worstEncode))
                .font(AppFont.detail)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

#if os(macOS)
struct GimbalPreviewCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu(Text(verbatim: "Debug")) {
            Button { openWindow(id: GimbalPreviewView.windowID) } label: { Text(verbatim: "Gimbal Preview") }
        }
    }
}
#endif

// MARK: - 状态

@Observable
@MainActor
final class GimbalPreviewModel {
    enum Source: String, CaseIterable, Identifiable {
        /// 演示片时间线、等待、专注、暂停、休息，以及现有圆环（性能基线）
        case demo, idle, focus, paused, rest, ring
        var id: String { rawValue }
    }

    private static let focusMinutes = 25, restMinutes = 5

    var source: Source { didSet { if source != oldValue { seek(to: 0) } } }
    var framesPerSecond: Int
    var isPlaying = true { willSet { rebase() } }
    var rate = 1.0 { willSet { rebase() } }

    /// 时间轴：anchor 时刻（媒体时间）对应 origin 秒
    private var origin = 0.0
    private var anchor = CACurrentMediaTime()

    init() {
        let defaults = UserDefaults.standard
        source = defaults.string(forKey: "GimbalSource").flatMap(Source.init) ?? .demo
        framesPerSecond = defaults.integer(forKey: "GimbalFPS") == 60 ? 60 : DesignTokens.Gimbal.Display.framesPerSecond
        origin = defaults.double(forKey: "GimbalPosition")
    }

    /// 画面在动：等待和暂停时画一张就停
    var isMoving: Bool { isPlaying && source != .idle && source != .paused }

    var duration: Double {
        switch source {
        case .demo: GimbalDemoTimeline.standard.duration
        case .rest: Double(Self.restMinutes * 60)
        case .idle, .focus, .paused, .ring: Double(Self.focusMinutes * 60)
        }
    }

    /// 静止画面的内容标识
    var revision: AnyHashable { [AnyHashable(source), AnyHashable(origin), AnyHashable(isMoving)] }

    func position(at time: Double) -> Double {
        let moved = isMoving ? (time - anchor) * rate : 0
        return (origin + moved).truncatingRemainder(dividingBy: duration)
    }

    func seek(to position: Double) {
        origin = min(max(0, position), duration - 0.001)
        anchor = CACurrentMediaTime()
    }

    func jump(to chapter: GimbalDemoTimeline.Chapter) { seek(to: GimbalDemoTimeline.standard.start(of: chapter)) }

    private func rebase() {
        let now = CACurrentMediaTime()
        origin = position(at: now)
        anchor = now
    }

    func frame(at time: Double) -> GimbalFrame {
        typealias M = GimbalMotion
        let focus = Self.focusMinutes, rest = Self.restMinutes, e = position(at: time)
        func frame(_ stage: M.Stage, total: Double, direction: Double, completed: Int) -> GimbalFrame {
            let minute = M.minuteBead(elapsed: e)
            return GimbalFrame(
                pose: M.running(direction * M.phase(elapsed: e, total: total)),
                minuteBead: direction * minute, secondBead: direction * M.secondBead(elapsed: e),
                roundBead: M.roundBead(stage: stage, completed: completed, minutes: minute, focus: focus, rest: rest),
                teeth: GimbalFrame.blends(at: e) { M.teeth(focus: focus, rest: rest, stage: stage, lit: M.litCount(elapsed: $0)) })
        }
        switch source {
        case .demo:
            return GimbalDemoTimeline.standard.frame(at: e)
        case .focus, .paused:
            return frame(.focus, total: Double(focus * 60), direction: 1, completed: 0)
        case .rest:
            return frame(.rest, total: Double(rest * 60), direction: -1, completed: 1)
        case .idle, .ring:
            return GimbalFrame(pose: M.iconPose, minuteBead: 0, secondBead: 0, roundBead: 0,
                               teeth: M.teeth(focus: focus, rest: rest).map(GimbalToothBlend.steady))
        }
    }

    func clock(at time: Double) -> String {
        switch source {
        case .demo: GimbalDemoTimeline.standard.state(at: position(at: time)).clock
        case .idle: TimerDisplay.remainingText(Double(Self.focusMinutes * 60))
        case .focus, .paused, .rest, .ring: TimerDisplay.remainingText(duration - position(at: time))
        }
    }

    // MARK: - 现有圆环（基线）

    /// 只在内存里的计时：不发通知、不记录、不写用户数据
    @ObservationIgnored private(set) lazy var ringStore: TimerStore = {
        let suite = "gimbal-preview"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let store = TimerStore(snapshots: SessionSnapshotStore(defaults: defaults), alerts: Silent(), feedback: Silent(), recorder: Silent(),
                               initialConfig: .fallback, schedulesDeadline: false, settings: { EngineSettings(autoLoop: false) })
        store.send(.start)
        return store
    }()

    private final class Silent: AlertScheduling, FeedbackPlaying, FocusRecording {
        func replace(with specs: [AlertSpec], style: AlertStyle) {}
        func cancelAll() {}
        func stopAlarm(id: String) {}
        func play(_ cue: SoundCue) {}
        func haptic(_ cue: HapticCue) {}
        func insert(_ draft: FocusRecordDraft) {}
    }
}
#endif
