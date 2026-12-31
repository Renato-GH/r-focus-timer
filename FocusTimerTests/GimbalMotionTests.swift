//
//  GimbalMotionTests.swift
//  FocusTimerTests
//
//  三环万向架的动作规则：和参考实现导出的抽样数据逐项比对，再检查规则本身的性质
//

import Foundation
import Testing
import simd
@testable import FocusTimer

struct GimbalMotionTests {
    private typealias M = GimbalMotion
    private typealias Tokens = DesignTokens.Gimbal.Motion
    private let tolerance = 1e-4

    // MARK: - 对照数据

    private struct Fixture: Decodable {
        struct Frame: Decodable {
            let i: Int, pose: [Double], green: Double, purple: Double, pearl: Double, teeth: String, clock: String
        }
        struct Extra: Decodable { let kind: String, args: [Double], pose: [Double] }
        struct Teeth: Decodable { let focus: Int, rest: Int, stage: String, lit: Int, spread: Double, teeth: String }
        let fps: Int, count: Int, cuts: [Int]
        let frames: [Frame], extra: [Extra], teeth: [Teeth]
    }

    private final class BundleToken {}

    private func fixture() throws -> Fixture {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "gimbal-motion", withExtension: "json"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    private func numbers(_ pose: GimbalPose) -> [Double] {
        pose.all.flatMap { m in [m.columns.0, m.columns.1, m.columns.2].flatMap { [$0.x, $0.y, $0.z] } }
    }

    private func worst(_ a: [Double], _ b: [Double]) -> Double {
        a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? 0 : .infinity
    }

    private func letters(_ teeth: [GimbalTooth]) -> String {
        String(teeth.map { tooth -> Character in
            switch tooth {
            case .blank: "b"
            case .blankDimmed: "d"
            case .focusPlanned: "o"
            case .focusElapsed: "O"
            case .restPlanned: "g"
            case .restElapsed: "G"
            }
        })
    }

    /// 两个姿态之间最大的转角（度）
    private func angle(_ a: GimbalPose, _ b: GimbalPose) -> Double {
        zip(a.all, b.all).map { p, q in
            let trace = dot(p.columns.0, q.columns.0) + dot(p.columns.1, q.columns.1) + dot(p.columns.2, q.columns.2)
            return acos(M.clamp((trace - 1) / 2, -1, 1)) * 180 / .pi
        }.max() ?? 0
    }

    // MARK: - 和参考实现一致

    @Test func demoTimelineMatchesReference() throws {
        let fixture = try fixture(), timeline = GimbalDemoTimeline.standard
        #expect(timeline.frameCount == fixture.count)
        #expect(timeline.cuts == fixture.cuts)
        #expect(fixture.frames.count > 200)
        for frame in fixture.frames {
            let state = timeline.state(at: Double(frame.i) / Double(fixture.fps))
            #expect(worst(numbers(state.pose), frame.pose) < tolerance, "第 \(frame.i) 帧的姿态")
            #expect(worst([state.minuteBead, state.secondBead, state.roundBead],
                          [frame.green, frame.purple, frame.pearl]) < tolerance, "第 \(frame.i) 帧的珠子")
            #expect(letters(state.teeth) == frame.teeth, "第 \(frame.i) 帧的齿")
            #expect(state.clock == frame.clock, "第 \(frame.i) 帧的倒计时")
        }
    }

    @Test func posesOutsideTheDemoMatchReference() throws {
        for item in try fixture().extra {
            let a = item.args
            let pose = switch item.kind {
            case "running": M.running(M.phase(elapsed: a[0], total: a[1]))
            case "unfold": M.unfold(a[0], phase: a[1], startPhase: a[2])
            default: M.settle(from: a[0], after: a[1], next: a[2])
            }
            #expect(worst(numbers(pose), item.pose) < tolerance, "\(item.kind) \(a)")
        }
    }

    @Test func teethMatchReference() throws {
        for item in try fixture().teeth {
            let stage: M.Stage = item.stage == "focus" ? .focus : item.stage == "rest" ? .rest : .idle
            let teeth = M.teeth(focus: item.focus, rest: item.rest, stage: stage, lit: item.lit, spread: item.spread)
            #expect(letters(teeth) == item.teeth, "\(item.focus)+\(item.rest) \(item.stage) \(item.lit) \(item.spread)")
        }
    }

    // MARK: - 姿态

    @Test func everyWholeMinuteReturnsToTheIconPose() {
        for minute in -60...120 {
            #expect(angle(M.running(Double(60 * minute)), M.iconPose) < tolerance)
        }
    }

    @Test(arguments: [60.0, 90, 1500, 1530, 3120, 7200])
    func startsAndEndsAtTheIconPoseWithoutGoingBackwards(total: Double) {
        #expect(angle(M.running(M.phase(elapsed: 0, total: total)), M.iconPose) < tolerance)
        #expect(angle(M.running(M.phase(elapsed: total, total: total)), M.iconPose) < tolerance)
        let phases = (0...5000).map { M.phase(elapsed: Double($0) * total / 5000, total: total) }
        #expect(zip(phases, phases.dropFirst()).allSatisfy { $1 - $0 >= -1e-9 })
    }

    @Test func unfoldEndsExactlyOnTheRunningPose() {
        #expect(angle(M.unfold(Tokens.unfold), M.iconPose) < tolerance)
        #expect(angle(M.unfold(Tokens.unfold, phase: 37), M.running(37)) < tolerance)
    }

    /// 启动时正在计时、跳过后下一段已经开始：过程中不能跳
    @Test(arguments: [3.0, 9.9, 28, 59])
    func overlappingTransitionsStayContinuous(start: Double) {
        let step = 0.005
        let unfold = (0...500).map { M.unfold(Double($0) * step, phase: start + Double($0) * step, startPhase: start) }
        let settle = (0...500).map { i in
            M.settle(from: start, after: Double(i) * step, next: -M.phase(elapsed: Double(i) * step, total: 300))
        }
        for poses in [unfold, settle] {
            let fastest = zip(poses, poses.dropFirst()).map { angle($0, $1) / step }.max() ?? 0
            #expect(fastest < 450)
        }
        #expect(angle(unfold[500], M.running(start + 2.5)) < tolerance)
        #expect(angle(settle[500], M.running(-M.phase(elapsed: 2.5, total: 300))) < tolerance)
    }

    @Test func settleTakesTheShortWayHome() {
        for i in 0..<240 {
            let phase = Double(i) * 0.25, duration = M.settleDuration(from: phase)
            #expect((Tokens.settle.min...Tokens.settle.max).contains(duration))
            #expect(angle(M.settle(from: phase, after: 0), M.running(phase)) < tolerance)
            #expect(angle(M.settle(from: phase, after: duration), M.iconPose) < tolerance)
        }
    }

    @Test func outerRingTiltStaysInRange() {
        for i in 0..<240 {
            let tilt = acos(dot(M.running(Double(i) * 0.25).outer.columns.2, M.view)) * 180 / .pi
            #expect(tilt > 30 - tolerance && tilt < 36 + tolerance)
        }
    }

    @Test func pauseCoastsAndResumeCatchesUp() {
        #expect(abs(M.paused(at: 100, since: 9) - 100.4) < 1e-9)
        #expect(abs(M.resumed(at: 100, since: 0) - 100.4) < 1e-9)
        #expect(abs(M.resumed(at: 100, since: 0.8) - 100) < 1e-9)
    }

    // MARK: - 珠子

    @Test(arguments: [2, 5, 25, 52])
    func minuteBeadFinishesItsLastStepThenRollsHome(minutes: Int) {
        let before = M.minuteBead(elapsed: Double(minutes * 60) - 1e-6)
        #expect(M.minuteBeadArriving(0, minutes: minutes) == Double(minutes - 1))
        #expect(before == Double(minutes - 1))
        #expect(abs(M.minuteBeadArriving(0.9, minutes: minutes) - Double(minutes)) < 1e-9)
        #expect(M.minuteBeadArriving(9, minutes: minutes) == 0)
    }

    @Test func roundBeadMovesAQuarterTurnPerRound() {
        #expect(M.roundBead(stage: .focus, completed: 0, minutes: 0, focus: 25, rest: 5) == 0)
        #expect(M.roundBead(stage: .focus, completed: 0, minutes: 25, focus: 25, rest: 5) == 75)
        #expect(M.roundBead(stage: .rest, completed: 1, minutes: 0, focus: 25, rest: 5) == 75)
        #expect(M.roundBead(stage: .rest, completed: 1, minutes: 5, focus: 25, rest: 5) == 90)
    }

    // MARK: - 齿

    @Test func longFocusRestartsTheCircleAfterAnHour() {
        let first = M.teeth(focus: 90, rest: 10, stage: .focus, lit: M.litCount(elapsed: 59 * 60 + 30))
        #expect(first.filter { $0 == .focusElapsed }.count == 60)
        let second = M.teeth(focus: 90, rest: 10, stage: .focus, lit: M.litCount(elapsed: 60 * 60 + 30))
        #expect(second.filter { $0 == .focusElapsed }.count == 1)
        #expect(second.filter { $0 == .focusPlanned }.count == 30)
        #expect(second.filter { $0 == .blank }.count == 29)
    }

    /// 专注正好 60、120 分钟，到点时整圈亮着，不退回只剩 12 点一根
    @Test(arguments: [60, 120])
    func wholeCirclesStayLitOnArrival(minutes: Int) {
        for lit in [minutes, minutes + 1] {
            let teeth = M.teeth(focus: minutes, rest: 5, stage: .focus, lit: lit)
            #expect(teeth.allSatisfy { $0 == .focusElapsed }, "已亮 \(lit) 根")
        }
    }

    @Test func toothColourFadesThroughBlackAndSettles() throws {
        let change = 1.0
        func blend(_ t: Double) -> GimbalToothBlend {
            GimbalFrame.blends(at: t) { [$0 < change ? .focusPlanned : .focusElapsed] }[0]
        }
        #expect(blend(change - 0.01) == .steady(.focusPlanned))
        #expect(blend(change + Tokens.toothFade * 1.1) == .steady(.focusElapsed))
        let early = blend(change + Tokens.toothFade * 0.25), late = blend(change + Tokens.toothFade * 0.75)
        #expect(early.weights.from > 0 && early.weights.to == 0)
        #expect(late.weights.from == 0 && late.weights.to > 0)
    }

    /// 总长为 0 时停在图标姿态，不能算出 NaN
    @Test func phaseOfAnEmptySessionStaysAtRest() {
        #expect(GimbalMotion.phase(elapsed: 0, total: 0) == 0)
        #expect(GimbalMotion.running(GimbalMotion.phase(elapsed: 5, total: 0)) == GimbalMotion.iconPose)
    }
}
