//
//  GimbalShortPhaseTests.swift
//  FocusTimerTests
//
//  不足 1 分钟的阶段：三环按正常速度转、怎么打断都不跳，外齿按秒，珍珠不前进
//

import Foundation
import Testing
import simd
@testable import FocusTimer

nonisolated struct GimbalShortPhaseTests {
    private typealias M = GimbalMotion
    private typealias Tokens = DesignTokens.Gimbal.Motion

    static let pairs = [(1, 1), (2, 3), (4, 6), (5, 5), (30, 30), (59, 59), (1500, 30), (30, 300), (1, 59), (60, 1), (3, 90)]

    private func angle(_ a: GimbalPose, _ b: GimbalPose) -> Double {
        zip(a.all, b.all).map { p, q in
            let d = max(length(p.columns.0 - q.columns.0), length(p.columns.1 - q.columns.1), length(p.columns.2 - q.columns.2))
            return 2 * asin(min(1, d / 2)) * 180 / .pi
        }.max() ?? 0
    }

    private func gap(_ a: Double, _ b: Double, per turn: Double) -> Double { abs((a - b) - turn * ((a - b) / turn).rounded()) }

    /// 逐帧看有没有跳；返回最后一帧
    @discardableResult
    private func checkContinuity(_ scenario: GimbalScenario, _ location: SourceLocation = #_sourceLocation) -> GimbalFrame? {
        let fps = 240.0, name = "\(scenario.work)+\(scenario.rest)"
        var last: (t: Double, frame: GimbalFrame)?, worst = [0.0, 0, 0, 0]
        scenario.play(framesPerSecond: fps) { t, now in
            defer { last = (t, now) }
            // 跳过中间那段时不比
            guard let last, t - last.t < 1.5 / fps else { return }
            let moved = [angle(now.pose, last.frame.pose), gap(now.minuteBead, last.frame.minuteBead, per: 60),
                         gap(now.secondBead, last.frame.secondBead, per: 60), gap(now.roundBead, last.frame.roundBead, per: 360)]
            for i in moved.indices where moved[i] > worst[i] || moved[i].isNaN { worst[i] = moved[i] }
        }
        // 和现有的打断测试同样的上限：三环 900 度/秒、珠子每步 0.4 格、珍珠每步 3 度
        #expect(worst[0] < 900 / fps && worst[1] < 0.4 && worst[2] < 0.4 && worst[3] < 3, "\(name) 最大一步 \(worst)", sourceLocation: location)
        return last?.frame
    }

    // MARK: - 不跳

    @Test(arguments: pairs, [true, false])
    func arrivingNeverJumps(lengths: (Int, Int), autoLoop: Bool) {
        var steps: [GimbalScenario.Step] = [.unfold, .run(1.3)]
        for _ in 0..<4 { steps += [.send(.start), .run(1.5), .nearEnd(1.6), .run(4)] }
        checkContinuity(GimbalScenario(work: lengths.0, rest: lengths.1, autoLoop: autoLoop, steps: steps))
    }

    @Test(arguments: pairs, [0.05, 0.31, 0.9, 1.7])
    func interruptionsNeverJump(lengths: (Int, Int), wait: Double) {
        let steps: [GimbalScenario.Step] = [
            .send(.start), .run(wait), .send(.pause), .run(wait), .send(.resume), .run(wait), .send(.pause), .run(1.2), .send(.resume),
            .nearEnd(wait), .run(wait * 2), .send(.skip), .run(wait), .send(.start), .run(wait), .send(.skip), .send(.start), .run(wait),
            .send(.reset), .run(wait), .send(.start), .run(wait), .send(.reset), .run(6)
        ]
        // 收完以后回到图标姿态，珠子都在 12 点
        let end = checkContinuity(GimbalScenario(work: lengths.0, rest: lengths.1, steps: steps))
        #expect(end.map { angle($0.pose, M.iconPose) < 1e-6 && abs($0.minuteBead) < 1e-9 && abs($0.secondBead) < 1e-9 } == true)
    }

    // MARK: - 三环

    /// 1 到 59 秒：从静止起步、停住，走过的正好是真实时间，不为凑整圈加速
    @Test(arguments: 1..<60)
    func shortPhasesTurnAtTheirNaturalSpeed(total: Int) {
        let total = Double(total)
        #expect(M.phase(elapsed: 0, total: total) == 0 && abs(M.phase(elapsed: total, total: total) - total) < 1e-9)
        #expect(M.speed(elapsed: 0, total: total) == 0 && M.speed(elapsed: total, total: total) == 0)
        for i in 0..<400 {
            let e = Double(i) * total / 400, d = total / 400
            let speed = (M.phase(elapsed: e + d, total: total) - M.phase(elapsed: e, total: total)) / d
            #expect(speed >= 0 && speed < 1.34, "\(total) 秒的第 \(e) 秒速度 \(speed)")
        }
    }

    /// 自动循环时直接接着转：每段的转速都不超过正常范围，不会为了归位甩一下
    @Test(arguments: [(1, 1), (4, 6), (5, 5), (30, 30)])
    func loopingCarriesOnFromWhereItStopped(lengths: (Int, Int)) {
        let fps = 240.0
        var last: GimbalFrame?, fastest = 0.0
        GimbalScenario(work: lengths.0, rest: lengths.1, steps: [.send(.start), .run(Double(lengths.0 + lengths.1) * 2.5)]).play(framesPerSecond: fps) { _, now in
            if let last { fastest = max(fastest, angle(now.pose, last.pose) * fps) }
            last = now
        }
        #expect(fastest < 80, "最快 \(fastest) 度/秒")
    }

    // MARK: - 珠子和齿

    /// 两段都不足 1 分钟：一根齿 1 秒，绿珠每秒一格
    @Test func shortPresetsCountInSeconds() throws {
        var frames: [Int: GimbalFrame] = [:]
        GimbalScenario(work: 4, rest: 6, steps: [.send(.start), .run(10)]).play(framesPerSecond: 10) { t, frame in
            frames[Int((t * 10).rounded())] = frame
        }
        let focus = try #require(frames[38]), rest = try #require(frames[98])
        #expect(focus.minuteBead == 3 && focus.secondBead == 3)
        #expect(focus.teeth.map(\.to) == M.teeth(focus: 4, rest: 6, stage: .focus, lit: 4))
        #expect(rest.minuteBead == -5 && rest.teeth.map(\.to) == M.teeth(focus: 4, rest: 6, stage: .rest, lit: 6))
    }

    /// 只有一段不足 1 分钟：仍按分钟，短的那段也看得出来
    @Test(arguments: [(1500, 30, 26, 1), (30, 300, 1, 5)])
    func mixedPresetsStillCountInMinutes(work: Int, rest: Int, focusTeeth: Int, restTeeth: Int) {
        var idle: GimbalFrame?
        GimbalScenario(work: work, rest: rest, steps: [.run(1)]).play { _, frame in idle = frame }
        #expect(idle?.teeth.count { $0.to == .focusPlanned } == focusTeeth)
        #expect(idle?.teeth.count { $0.to == .restPlanned } == restTeeth)
    }

    /// 上一段的收尾不超过下一段的一半，之后就是下一段自己的样子
    @Test(arguments: [(1, 1), (2, 3), (4, 6), (5, 5), (30, 30), (1500, 5)])
    func closingLeavesHalfOfTheNextPhase(lengths: (Int, Int)) throws {
        var after: GimbalFrame?
        let half = Double(lengths.1) / 2
        GimbalScenario(work: lengths.0, rest: lengths.1, steps: [.send(.start), .nearEnd(1), .run(1 + half + 0.35)]).play(framesPerSecond: 240) { _, frame in after = frame }
        let frame = try #require(after)
        #expect(frame.minuteBead <= 0 && frame.teeth.allSatisfy { $0.to != .focusElapsed })
        #expect(frame.teeth[0].to == .restElapsed)
    }

    /// 专注不写记录，珍珠就一直不动；够 1 分钟的照常走
    @Test func roundBeadOnlyMovesForRecordedFocus() {
        func travel(_ work: Int, _ rest: Int) -> Double {
            var values: [Double] = []
            let steps: [GimbalScenario.Step] = [.send(.start), .run(1), .nearEnd(1), .run(3), .nearEnd(1), .run(3), .nearEnd(1), .run(3)]
            GimbalScenario(work: work, rest: rest, steps: steps).play { _, frame in values.append(frame.roundBead) }
            return (values.max() ?? 0) - (values.min() ?? 0)
        }
        #expect(travel(4, 6) == 0 && travel(59, 300) == 0)
        #expect(travel(60, 6) > 90)
    }

    // MARK: - 减弱动态效果

    /// 三环不动；珠子换位置时几乎看不见
    @Test(arguments: pairs)
    func reducedMotionOnlyFades(lengths: (Int, Int)) {
        var last: GimbalFrame?, lastTime = 0.0
        let steps: [GimbalScenario.Step] = [.send(.start), .run(3), .nearEnd(2), .run(5), .send(.pause), .run(1), .send(.resume), .run(2), .send(.reset), .run(2)]
        // 帧率不整除，免得取样正好落在整秒的浮点误差上
        GimbalScenario(work: lengths.0, rest: lengths.1, steps: steps).play(framesPerSecond: 233, reduceMotion: true) { t, now in
            defer { (last, lastTime) = (now, t) }
            #expect(now.pose == M.iconPose)
            // 跳过中间那段时不比
            guard let last, t - lastTime < 0.01 else { return }
            if now.secondBead != last.secondBead { #expect(now.beadOpacity.y < 0.2 && last.beadOpacity.y < 0.2, "第 \(t) 秒") }
            if now.minuteBead != last.minuteBead { #expect(now.beadOpacity.x < 0.2 && last.beadOpacity.x < 0.2, "第 \(t) 秒") }
        }
        #expect(last?.minuteBead == 0 && last?.secondBead == 0)
    }
}
