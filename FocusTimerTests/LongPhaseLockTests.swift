//
//  LongPhaseLockTests.swift
//  FocusTimerTests
//
//  专注和休息都不少于 1 分钟的预设，画面、统计、提醒、轮数都不能变。
//  对照数据是放宽最短时长之前（07d45dd）的代码算出来的
//

import Foundation
import Testing
@testable import FocusTimer

nonisolated struct LongPhaseLockTests {
    private struct Sample: Decodable {
        /// 第几段、是否减弱动态效果、第几帧
        let s: Int, r: Bool, i: Int
        let v: [Double], t: String
    }

    private final class BundleToken {}

    @Test(arguments: [false, true])
    func gimbalPictureStaysTheSame(reduceMotion: Bool) throws {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "gimbal-locked", withExtension: "json"))
        let samples = try JSONDecoder().decode([Sample].self, from: Data(contentsOf: url)).filter { $0.r == reduceMotion }
        #expect(samples.count > 100)
        for (index, scenario) in GimbalScenario.locked.enumerated() {
            let expected = Dictionary(uniqueKeysWithValues: samples.filter { $0.s == index }.map { ($0.i, $0) })
            var i = 0, compared = 0
            scenario.play(reduceMotion: reduceMotion) { t, frame in
                defer { i += 1 }
                guard let sample = expected[i] else { return }
                compared += 1
                let worst = zip(GimbalScenario.numbers(frame), sample.v).map { abs($0 - $1) }.max() ?? .infinity
                #expect(worst < 2e-5, "\(scenario.work)+\(scenario.rest) 第 \(t) 秒差 \(worst)")
                #expect(GimbalScenario.letters(frame) == sample.t, "\(scenario.work)+\(scenario.rest) 第 \(t) 秒的齿")
            }
            #expect(compared == expected.count)
        }
    }

    /// 一轮不少于 2 分 30 秒：仍是 4 轮，提醒链和时间线整条都在
    @Test(arguments: [(1500, 300), (3000, 600), (90, 61), (90, 60), (7259, 3659)])
    func roundsAlertsAndTimelineStayTheSame(work: Int, rest: Int) throws {
        let t0 = Date(timeIntervalSince1970: 1_790_589_600), looping = EngineSettings(autoLoop: true)
        let config = SessionConfig(presetID: nil, presetName: "测试", workSeconds: work, restSeconds: rest)
        let (running, effects) = FocusTimerEngine.reduce(.idle(phase: .work, config: config), .start, now: t0, settings: looping)
        let chain = try #require(effects.compactMap { if case .scheduleAlerts(let specs) = $0 { specs } else { nil } }.first)
        #expect(chain.map(\.fireDate) == (0..<8).map { t0.addingTimeInterval(Double(($0 / 2) * (work + rest) + ($0 % 2 == 0 ? work : work + rest))) })
        #expect(chain.map(\.nextPhaseAutoStarts) == Array(repeating: true, count: 7) + [false])
        let timeline = FocusTimerEngine.timeline(from: running, now: t0, settings: looping)
        #expect(timeline.count == 9 && timeline.last?.isIdle == true)

        // 逐段到点：每次只记一条专注、出一次声音，不重排提醒
        var state = running, records = 0
        for spec in chain {
            let (next, effects) = FocusTimerEngine.reduce(state, .tick, now: spec.fireDate, settings: looping)
            let recorded = effects.count { if case .record = $0 { true } else { false } }
            #expect(recorded == (spec.endingPhase == .work ? 1 : 0))
            #expect(effects.count == recorded + 3)
            (state, records) = (next, records + recorded)
        }
        #expect(state == .idle(phase: .work, config: config) && records == 4)
    }

    @MainActor @Test func wholeMinuteAlertsReadTheSame() {
        for minutes in [1, 5, 25] {
            let spec = AlertSpec(identifier: "", fireDate: .now, endingPhase: .work, nextPhaseAutoStarts: true, nextPhaseSeconds: minutes * 60, presetName: "")
            #expect(NotificationService.body(for: spec) == String(localized: "Focus session complete! Your \(minutes)-minute break has started."))
        }
    }
}
