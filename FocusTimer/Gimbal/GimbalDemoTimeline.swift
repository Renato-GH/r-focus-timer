//
//  GimbalDemoTimeline.swift
//  FocusTimer
//
//  演示时间线：把启动、切换预设、开始、暂停、继续、到点、休息、重置串成约 90 秒。
//  只给调试预览页和单元测试用，正式界面不用
//

#if DEBUG
import Foundation
import simd

nonisolated struct GimbalDemoTimeline: Sendable {
    /// 某一时刻的状态
    struct State: Sendable {
        var pose: GimbalPose
        var minuteBead = 0.0
        var secondBead = 0.0
        var roundBead = 0.0
        var teeth: [GimbalTooth]
        var clock: String
    }

    enum Chapter: String, CaseIterable, Identifiable, Sendable {
        case unfold, idle, presets, start, pause, resume, focusFast, focusEnd
        case arrive, restFast, restEnd, roundEnd, secondRound, secondFast, beforeReset, reset
        var id: String { rawValue }
    }

    private struct Segment: Sendable {
        let chapter: Chapter
        /// 首帧编号和帧数（按 25 帧取整）
        let start: Int, count: Int
        let state: @Sendable (Double) -> State
    }

    static let framesPerSecond = 25
    static let standard = GimbalDemoTimeline()

    private let segments: [Segment]
    let frameCount: Int
    var duration: Double { Double(frameCount) / Double(Self.framesPerSecond) }
    /// 每段首帧，最后一项是总帧数
    var cuts: [Int] { segments.map(\.start) + [frameCount] }

    func start(of chapter: Chapter) -> Double {
        Double(segments.first { $0.chapter == chapter }?.start ?? 0) / Double(Self.framesPerSecond)
    }

    func state(at time: Double) -> State {
        let rate = Double(Self.framesPerSecond)
        let position = GimbalMotion.clamp(time * rate, 0, Double(frameCount - 1))
        // 按帧号取整时留一点余量，免得 k / 25 × 25 落到上一段
        let segment = segments.last { Double($0.start) <= position + 1e-6 } ?? segments[0]
        return segment.state(max(0, position - Double(segment.start)) / rate)
    }

    func frame(at time: Double) -> GimbalFrame {
        let now = state(at: time)
        return GimbalFrame(pose: now.pose, minuteBead: now.minuteBead, secondBead: now.secondBead,
                           roundBead: now.roundBead, teeth: GimbalFrame.blends(at: time) { state(at: $0).teeth })
    }

    // MARK: - 时间线

    private init() {
        typealias M = GimbalMotion
        typealias Tokens = DesignTokens.Gimbal.Motion
        let focus = 25, rest = 5
        let focusSeconds = Double(focus * 60), restSeconds = Double(rest * 60)

        var segments: [Segment] = []
        var frames = 0
        func play(_ chapter: Chapter, _ duration: Double, _ state: @escaping @Sendable (Double) -> State) {
            let count = Int((duration * Double(Self.framesPerSecond)).rounded(.toNearestOrEven))
            segments.append(Segment(chapter: chapter, start: frames, count: count, state: state))
            frames += count
        }
        /// 专注的一段，从已走 a 秒到 b 秒；fast 不为空时快进，用 fast 秒走完
        func playFocus(_ chapter: Chapter, _ a: Double, _ b: Double, fast: Double? = nil, completed: Int = 0) {
            play(chapter, fast ?? (b - a)) { t in
                let (e, q) = fast.map { Self.hurry(t, $0, a, b) } ?? (a + t, M.phase(elapsed: a + t, total: focusSeconds))
                let minute = fast == nil ? M.minuteBead(elapsed: e) : M.stepped(e / 60, duration: 0.8)
                return State(
                    pose: M.running(q), minuteBead: minute, secondBead: M.secondBead(elapsed: fast == nil ? e : q),
                    roundBead: M.roundBead(stage: .focus, completed: completed, minutes: minute, focus: focus, rest: rest),
                    teeth: M.teeth(focus: focus, rest: rest, stage: .focus, lit: M.litCount(elapsed: e)),
                    clock: Self.clock(focusSeconds - e))
            }
        }
        func playRest(_ chapter: Chapter, _ a: Double, _ b: Double, fast: Double? = nil) {
            play(chapter, fast ?? (b - a)) { t in
                let (e, q) = fast.map { Self.hurry(t, $0, a, b) } ?? (a + t, M.phase(elapsed: a + t, total: restSeconds))
                let minute = fast == nil ? M.minuteBead(elapsed: e) : M.stepped(e / 60, duration: 0.8)
                var state = State(
                    pose: M.running(-q), minuteBead: -minute, secondBead: -M.secondBead(elapsed: fast == nil ? e : q),
                    roundBead: M.roundBead(stage: .rest, completed: 1, minutes: minute, focus: focus, rest: rest),
                    teeth: M.teeth(focus: focus, rest: rest, stage: .rest, lit: M.litCount(elapsed: e)),
                    clock: Self.clock(restSeconds - e))
                // 刚到点：走完最后一格，停一下，绿珠边滚回边熄橙齿；薄荷绿的起点等它到了再亮
                if a == 0, t < Tokens.arriveHold + M.rollDuration(steps: Double(focus)) {
                    let bead = M.minuteBeadArriving(t, minutes: focus)
                    state.minuteBead = bead
                    state.teeth = M.teeth(focus: focus, rest: rest, stage: .focus, lit: Self.lit(behind: bead))
                    if t < Tokens.arriveHold {
                        state.roundBead = M.roundBead(stage: .focus, completed: 0, minutes: bead, focus: focus, rest: rest)
                    } else {
                        state.teeth = state.teeth.map { $0 == .blank ? .blankDimmed : $0 }
                    }
                    if t < 1 { state.secondBead = M.secondBeadArriving(t) }
                }
                return state
            }
        }
        @Sendable func idle(_ focus: Int, _ rest: Int, spread: Double, pose: GimbalPose = M.iconPose) -> State {
            State(pose: pose, teeth: M.teeth(focus: focus, rest: rest, spread: spread), clock: "\(focus):00")
        }

        play(.unfold, Tokens.unfold) { t in
            idle(focus, rest, spread: t > 2.1 ? (t - 2.1) / Tokens.reveal * Double(focus) : -1, pose: M.unfold(t))
        }
        play(.idle, 1.6) { t in idle(focus, rest, spread: (t + 0.4) / Tokens.reveal * Double(focus)) }
        for (a, b) in [(15, 3), (50, 10), (52, 17), (10, 2), (25, 5)] {
            play(.presets, 1.5) { t in idle(a, b, spread: t / Tokens.reveal * Double(max(a, b))) }
        }
        playFocus(.start, 0, 9)
        play(.pause, 2.2) { t in
            State(pose: M.running(M.paused(at: 9, since: t)), secondBead: M.secondBead(elapsed: min(9 + t, 9.3)),
                  teeth: M.teeth(focus: focus, rest: rest, stage: .focus, lit: 1), clock: Self.clock(focusSeconds - 9))
        }
        play(.resume, 4) { t in
            State(pose: M.running(M.resumed(at: 9 + t, since: t)), secondBead: M.secondBead(elapsed: max(9 + t, 9.3)),
                  teeth: M.teeth(focus: focus, rest: rest, stage: .focus, lit: 1), clock: Self.clock(focusSeconds - 9 - t))
        }
        playFocus(.focusFast, 13, focusSeconds - 8, fast: 8)
        playFocus(.focusEnd, focusSeconds - 8, focusSeconds)
        playRest(.arrive, 0, 10)
        playRest(.restFast, 10, restSeconds - 8, fast: 8)
        playRest(.restEnd, restSeconds - 8, restSeconds)
        play(.roundEnd, 3) { t in
            let bead = M.minuteBeadArriving(t, minutes: rest)
            let done = t > Tokens.arriveHold + M.rollDuration(steps: Double(rest))
            return State(
                pose: M.iconPose, minuteBead: -bead, secondBead: -M.secondBeadArriving(t),
                roundBead: M.roundBead(stage: .rest, completed: 1, minutes: t < Tokens.arriveHold ? bead : Double(rest), focus: focus, rest: rest),
                teeth: done ? M.teeth(focus: focus, rest: rest)
                    : M.teeth(focus: focus, rest: rest, stage: .rest, lit: Self.lit(behind: bead)),
                clock: done ? Self.clock(focusSeconds) : Self.clock(0))
        }
        let resetAt = 12.0 * 60 + 39
        playFocus(.secondRound, 0, 5, completed: 1)
        playFocus(.secondFast, 5, resetAt - 2, fast: 7, completed: 1)
        playFocus(.beforeReset, resetAt - 2, resetAt, completed: 1)
        play(.reset, 4.4) { t in
            let minutes = (resetAt / 60).rounded(.down)
            let roll = M.rollDuration(steps: minutes), back = M.settleDuration(from: resetAt)
            let bead = minutes * (1 - M.ease(t / roll))
            let seconds = 6 * M.secondBead(elapsed: resetAt)
            return State(
                pose: M.settle(from: resetAt, after: t), minuteBead: bead,
                secondBead: M.near(seconds, seconds) / 6 * (1 - M.ease(t / back)),
                roundBead: M.roundBead(stage: .focus, completed: 1, minutes: bead, focus: focus, rest: rest),
                teeth: t > max(back, roll) ? M.teeth(focus: focus, rest: rest)
                    : M.teeth(focus: focus, rest: rest, stage: .focus, lit: Self.lit(behind: bead)),
                clock: Self.clock(focusSeconds))
        }
        self.segments = segments
        frameCount = frames
    }

    /// 绿珠滚回时，它后面的齿跟着熄
    private static func lit(behind bead: Double) -> Int { Int((bead + 0.4).rounded(.down)) + 1 }

    /// 快进：duration 秒里从 a 走到 b。三环只走相差的零头（按 60 秒取余），两头各 1.5 秒加减速
    private static func hurry(_ t: Double, _ duration: Double, _ a: Double, _ b: Double) -> (elapsed: Double, phase: Double) {
        let extra = (b - a).truncatingRemainder(dividingBy: 60), ramp = 1.5
        let speed = (extra - duration) / (duration - ramp)
        let x: Double
        if t < ramp {
            x = t * t / (2 * ramp)
        } else if t < duration - ramp {
            x = t - ramp / 2
        } else {
            x = duration - ramp - (duration - t) * (duration - t) / (2 * ramp)
        }
        return (a + (b - a) * t / duration, a + t + speed * x)
    }

    private static func clock(_ seconds: Double) -> String {
        let s = max(0, Int((seconds - 1e-6).rounded(.up)))
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }
}
#endif
