//
//  GimbalStoryTests.swift
//  FocusTimerTests
//
//  计时状态 → 三环画面：和演示片时间线逐帧对照，再检查各种打断都不会跳
//

import Foundation
import Testing
import simd
@testable import FocusTimer

nonisolated struct GimbalStoryTests {
    private typealias M = GimbalMotion
    private typealias Tokens = DesignTokens.Gimbal.Motion
    private let demo = GimbalDemoTimeline.standard
    private let t0 = 800_000_000.0

    private func config(_ work: Int, _ rest: Int) -> SessionConfig {
        SessionConfig(presetID: UUID(uuidString: "00000000-0000-0000-0000-000000000001"), presetName: "测试", workSeconds: work, restSeconds: rest)
    }

    private func date(_ t: Double) -> Date { Date(timeIntervalSinceReferenceDate: t) }

    /// 已走 elapsed 秒、正在计时
    private func running(_ phase: Phase, _ config: SessionConfig, elapsed: Double, at t: Double) -> ActiveSession {
        .running(phase: phase, config: config, phaseStart: date(t - elapsed), endDate: date(t - elapsed + Double(config.seconds(for: phase))),
                 pauseCount: 0, unattendedCycles: 0)
    }

    private func reduce(_ story: inout GimbalStory, _ event: TimerEvent, at t: Double, today: Int = 0, autoLoop: Bool = false) {
        let next = FocusTimerEngine.reduce(story.session, event, now: date(t), settings: EngineSettings(autoLoop: autoLoop)).0
        story.change(to: next, completedToday: today, at: t)
    }

    private func angle(_ a: GimbalPose, _ b: GimbalPose) -> Double {
        zip(a.all, b.all).map { p, q in
            // 小角度用弦长算，acos 在 1 附近误差太大
            let d = max(length(p.columns.0 - q.columns.0), length(p.columns.1 - q.columns.1), length(p.columns.2 - q.columns.2))
            return 2 * asin(min(1, d / 2)) * 180 / .pi
        }.max() ?? 0
    }

    private func gap(_ a: Double, _ b: Double, per turn: Double) -> Double { abs((a - b) - turn * ((a - b) / turn).rounded()) }

    /// story 在 start 之后的 seconds 秒，和演示片某一段的开头对齐比较
    private func compare(_ story: GimbalStory, from start: Double, to chapter: GimbalDemoTimeline.Chapter, offset: Double = 0, seconds: Double,
                         _ location: SourceLocation = #_sourceLocation) {
        for i in 0..<Int((seconds * 25).rounded()) {
            let s = Double(i) / 25, a = story.frame(at: start + s), b = demo.frame(at: demo.start(of: chapter) + offset + s)
            let errors = [angle(a.pose, b.pose), gap(a.minuteBead, b.minuteBead, per: 60), gap(a.secondBead, b.secondBead, per: 60),
                          gap(a.roundBead, b.roundBead, per: 360)]
            #expect(errors.allSatisfy { $0 < 1e-3 }, "\(chapter) 第 \(s) 秒：\(errors)", sourceLocation: location)
            // 抽样正好落在变色那一刻时，浮点误差会让两边差一根；前后 1 毫秒里有一次相同就算对
            let teeth = [0, -0.001, 0.001].map { zip(story.frame(at: start + s + $0).teeth, b.teeth).filter { $0.to != $1.to }.count }.min() ?? 0
            #expect(teeth == 0, "\(chapter) 第 \(s) 秒：\(teeth) 根齿不同", sourceLocation: location)
        }
    }

    // MARK: - 和演示片一致

    @Test func launchUnfoldsThenShowsThePlan() {
        var story = GimbalStory(session: .idle(phase: .work, config: config(1500, 300)), completed: 0, at: t0 - 1)
        story.unfold(at: t0)
        // 2.5 秒在演示片里取整成 62 帧，之后错开半帧，只比展开这一段
        compare(story, from: t0, to: .unfold, seconds: 2.44)
        #expect(story.frame(at: t0 + 4).teeth.map(\.to) == M.teeth(focus: 25, rest: 5))
        #expect(story.isMoving(at: t0 + 1) && !story.isMoving(at: t0 + 4))
    }

    @Test func switchingPresetsSpreadsTheNewPlan() {
        var story = GimbalStory(session: .idle(phase: .work, config: config(1500, 300)), completed: 0, at: t0)
        var other = config(900, 180)
        other.presetID = UUID()
        reduce(&story, .select(other), at: t0 + 5)
        compare(story, from: t0 + 5, to: .presets, seconds: 1.4)
    }

    @Test func startPauseResume() {
        var story = GimbalStory(session: .idle(phase: .work, config: config(1500, 300)), completed: 0, at: t0 - 9)
        reduce(&story, .start, at: t0)
        compare(story, from: t0, to: .start, seconds: 9)
        reduce(&story, .pause, at: t0 + 9)
        compare(story, from: t0 + 9, to: .pause, seconds: 2.2)
        #expect(!story.isMoving(at: t0 + 11.2))
        reduce(&story, .resume, at: t0 + 60)
        compare(story, from: t0 + 60, to: .resume, seconds: 4)
    }

    /// 自动进入休息：三环起步和绿珠滚回同时进行
    @Test func focusEndsIntoBreak() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 1492, at: t0), completed: 0, at: t0)
        compare(story, from: t0, to: .focusEnd, seconds: 8)
        reduce(&story, .tick, at: t0 + 8, today: 1, autoLoop: true)
        compare(story, from: t0 + 8, to: .arrive, seconds: 10)
    }

    @Test func breakEndsIntoIdle() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.rest, c, elapsed: 292, at: t0), completed: 1, at: t0)
        compare(story, from: t0, to: .restEnd, seconds: 8)
        reduce(&story, .tick, at: t0 + 8, today: 1)
        compare(story, from: t0 + 8, to: .roundEnd, seconds: 3)
    }

    @Test func resetRollsEverythingHome() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 12 * 60 + 37, at: t0), completed: 1, at: t0)
        reduce(&story, .reset, at: t0 + 2, today: 1)
        compare(story, from: t0 + 2, to: .reset, seconds: 4.4)
    }

    // MARK: - 演示片里没有的情况

    /// 没开自动：绿珠滚回后停在图标姿态，蓝齿压暗
    @Test func finishedFocusWaitsForTheBreak() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 1499, at: t0), completed: 2, at: t0)
        reduce(&story, .tick, at: t0 + 1.01, today: 3)
        let end = story.frame(at: t0 + 10)
        #expect(!story.isMoving(at: t0 + 10))
        #expect(angle(end.pose, M.iconPose) < 1e-6 && end.minuteBead == 0 && end.secondBead == 0)
        #expect(gap(end.roundBead, 90 * 2 + 75, per: 360) < 1e-9)
        #expect(end.teeth[0].to == .focusPlanned && end.teeth[59].to == .restPlanned && end.teeth[30].to == .blankDimmed)
    }

    /// 正好 60、120 分钟：到点整圈亮着，之后一起变暗，不经过「只剩 12 点一根」
    @Test(arguments: [60, 120])
    func wholeCircleStaysLitThenFadesTogether(minutes: Int) {
        let c = config(minutes * 60, 600)
        var story = GimbalStory(session: running(.work, c, elapsed: Double(minutes * 60) - 1, at: t0), completed: 0, at: t0)
        reduce(&story, .tick, at: t0 + 1, today: 1)
        for i in 0..<100 {
            let lit = story.frame(at: t0 + 1 + Double(i) / 25).teeth.filter { $0.to == .focusElapsed }.count
            #expect(lit == 60 || lit == 0, "第 \(i) 帧亮 \(lit) 根")
        }
        #expect(story.frame(at: t0 + 1.9).teeth.allSatisfy { $0.to == .focusElapsed })
    }

    /// 第二圈到点、重置时，绿珠只滚回零头，齿也只退这一圈
    @Test func secondLapRollsBackOnlyItsOwnPart() {
        let c = config(90 * 60, 600)
        var story = GimbalStory(session: running(.work, c, elapsed: 90 * 60 - 1, at: t0), completed: 0, at: t0)
        reduce(&story, .tick, at: t0 + 1, today: 1)
        let rolling = story.frame(at: t0 + 2.4)
        #expect(rolling.minuteBead < 30 && rolling.minuteBead > 0)
        #expect(rolling.teeth.filter { $0.to == .focusElapsed }.count <= 31)
        #expect(rolling.teeth[45].to == .blankDimmed)
    }

    /// 从后台回来：早就到点了，直接是最后的样子
    @Test func lateReturnSkipsTheMissedMotion() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 600, at: t0), completed: 0, at: t0)
        reduce(&story, .reconcile, at: t0 + 2000, today: 1)
        let now = story.frame(at: t0 + 2000)
        #expect(now.minuteBead == 0 && now.secondBead == 0 && angle(now.pose, M.iconPose) < 1e-6)
        #expect(gap(now.roundBead, 75, per: 360) < 1e-9)
        // 齿也不从旧画面淡过来
        #expect(now.teeth.allSatisfy { $0 == .steady($0.to) } && now.teeth[10].to == .focusPlanned)
    }

    /// 自动循环在后台连着过了几段：轮次以记录为准
    @Test func severalMissedPhasesUseTheRecords() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 0, at: t0), completed: 0, at: t0)
        reduce(&story, .reconcile, at: t0 + 1800 * 2 + 60.9, today: 2, autoLoop: true)
        #expect(story.session.phase == .work && story.session.isRunning)
        #expect(gap(story.frame(at: t0 + 1800 * 2 + 60.9).roundBead, 180 + 3, per: 360) < 1e-6)
    }

    /// 计时中跨过零点不归零，等到空闲
    @Test func roundBeadWaitsForIdleAfterMidnight() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 0.5, at: t0), completed: 3, at: t0)
        reduce(&story, .pause, at: t0 + 10, today: 0)
        #expect(gap(story.frame(at: t0 + 12).roundBead, 270, per: 360) < 1e-9)
        reduce(&story, .reset, at: t0 + 20, today: 0)
        #expect(gap(story.frame(at: t0 + 30).roundBead, 0, per: 360) < 1e-9)
    }

    /// 暂停中启动：展开后停在暂停时的样子，和重启前一样
    @Test func relaunchWhilePausedMatchesThePictureBefore() {
        let c = config(1500, 300)
        var story = GimbalStory(session: running(.work, c, elapsed: 754.1, at: t0), completed: 1, at: t0)
        reduce(&story, .pause, at: t0 + 0.02, today: 1)
        var again = GimbalStory(session: story.session, completed: 1, at: t0 + 100)
        again.unfold(at: t0 + 100)
        let a = story.frame(at: t0 + 90), b = again.frame(at: t0 + 110)
        #expect(angle(a.pose, b.pose) < 1e-6 && a.minuteBead == b.minuteBead && a.secondBead == b.secondBead && a.teeth == b.teeth)
        #expect(!again.isMoving(at: t0 + 110))
    }

    /// 展开还没完就到点：没开自动、开了自动都接得上
    @Test(arguments: [0.05, 0.4, 0.9, 1.3, 1.8, 2.3], [Phase.work, .rest])
    func arrivingWhileUnfoldingStaysContinuous(left: Double, phase: Phase) {
        for autoLoop in [false, true] {
            let c = config(1500, 300), total = Double(c.seconds(for: phase)), step = 1.0 / 240
            var story = GimbalStory(session: running(phase, c, elapsed: total - left, at: t0), completed: 1, at: t0)
            story.unfold(at: t0)
            var last = story.frame(at: t0), arrived = false
            for i in 1...(240 * 6) {
                let t = t0 + Double(i) * step
                if !arrived, t >= t0 + left {
                    arrived = true
                    reduce(&story, .tick, at: t, today: 2, autoLoop: autoLoop)
                }
                let now = story.frame(at: t), moved = angle(now.pose, last.pose)
                #expect(moved < 900 * step, "剩 \(left) 秒，第 \(t - t0) 秒转了 \(moved) 度")
                last = now
            }
            #expect(arrived)
        }
    }

    /// 随便什么时候按什么键，画面都不能跳
    @Test(arguments: 0..<60)
    func anyInterruptionStaysContinuous(seed: Int) {
        var random = SplitMix(state: UInt64(seed) &* 7919 &+ 17)
        // 预设最短 1 分钟
        let configs = [config(1500, 300), config(95, 61), config(130, 60), config(60 * 60, 600), config(90, 75), config(60, 61), config(7259, 3659)]
        var c = configs[seed % configs.count]
        let total = Double(c.workSeconds)
        let launch: ActiveSession = seed % 3 == 0 ? .idle(phase: .work, config: c) : running(.work, c, elapsed: Double.random(in: 0..<total, using: &random), at: t0)
        var story = GimbalStory(session: launch, completed: seed % 5, at: t0)
        if seed % 2 == 0 { story.unfold(at: t0) }
        let autoLoop = seed % 4 < 2
        let step = 1.0 / 240
        var t = t0, last = story.frame(at: t), today = seed % 5
        var next = t + Double.random(in: 0.05...4, using: &random)
        for _ in 0..<(240 * 25) {
            t += step
            if let end = story.session.endDate, end.timeIntervalSinceReferenceDate <= t {
                if story.session.phase == .work { today += 1 }
                reduce(&story, .tick, at: t, today: today, autoLoop: autoLoop)
            }
            if t >= next {
                next = t + Double.random(in: 0.05...4, using: &random)
                switch Int.random(in: 0..<6, using: &random) {
                case 0, 1: reduce(&story, story.session.isRunning ? .pause : .start, at: t, today: today, autoLoop: autoLoop)
                case 2: reduce(&story, .start, at: t, today: today, autoLoop: autoLoop)
                case 3: reduce(&story, .reset, at: t, today: today, autoLoop: autoLoop)
                case 4: reduce(&story, .skip, at: t, today: today, autoLoop: autoLoop)
                default:
                    c = configs.randomElement(using: &random) ?? c
                    c.presetID = UUID()
                    reduce(&story, .select(c), at: t, today: today, autoLoop: autoLoop)
                }
            }
            let now = story.frame(at: t)
            let moved = angle(now.pose, last.pose)
            // 三环最快约 450 度/秒，叠加时放宽到两倍
            #expect(moved < 900 * step, "种子 \(seed) 第 \(t - t0) 秒，三环一步转了 \(moved) 度")
            #expect(gap(now.minuteBead, last.minuteBead, per: 60) < 0.4, "种子 \(seed) 第 \(t - t0) 秒，绿珠 \(last.minuteBead) → \(now.minuteBead)")
            #expect(gap(now.secondBead, last.secondBead, per: 60) < 0.4, "种子 \(seed) 第 \(t - t0) 秒，紫珠 \(last.secondBead) → \(now.secondBead)")
            #expect(gap(now.roundBead, last.roundBead, per: 360) < 3, "种子 \(seed) 第 \(t - t0) 秒，珍珠 \(last.roundBead) → \(now.roundBead)")
            last = now
        }
    }

    /// 压暗、复原蓝齿时亮度不会先掉到全黑；换颜色的仍先暗后亮
    @Test func dimmingBlankTeethNeverGoesBlack() {
        for progress in stride(from: 0.0, through: 1, by: 0.05) {
            let dimming = GimbalToothBlend(from: .blank, to: .blankDimmed, progress: progress).weights
            #expect(abs(dimming.from + dimming.to - 1) < 1e-12)
        }
        let recolor = GimbalToothBlend(from: .blank, to: .focusPlanned, progress: 0.5).weights
        #expect(recolor.from == 0 && recolor.to == 0)
    }

    // MARK: - 减弱动态效果

    @Test func reducedMotionOnlyFadesBeadsAndTeeth() {
        let c = config(1500, 300)
        var story = GimbalStory(session: .idle(phase: .work, config: c), completed: 0, at: t0)
        story.unfold(at: t0)
        reduce(&story, .start, at: t0 + 1)
        var values = Set<Double>(), last = story.frame(at: t0 + 1, reduceMotion: true)
        for i in 1...(240 * 5) {
            let now = story.frame(at: t0 + 1 + Double(i) / 240, reduceMotion: true)
            #expect(now.pose == M.iconPose)
            values.insert(now.secondBead)
            // 换位置时必须几乎看不见
            if now.secondBead != last.secondBead { #expect(now.beadOpacity.y < 0.2 && last.beadOpacity.y < 0.2) }
            last = now
        }
        #expect(values == [0, 1, 2, 3, 4, 5].filter { values.contains($0) } .reduce(into: Set()) { $0.insert($1) })
        #expect(values.count >= 5)
        reduce(&story, .reset, at: t0 + 700)
        #expect(story.frame(at: t0 + 700.4, reduceMotion: true).minuteBead == 0)
        #expect(story.frame(at: t0 + 700.4, reduceMotion: true).beadOpacity == SIMD3(repeating: 1))
    }

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
