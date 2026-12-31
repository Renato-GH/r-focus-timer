//
//  GimbalScenario.swift
//  FocusTimerTests
//
//  把一串计时操作按真实时间走一遍，按帧取三环画面。锁定画面和检查连续性共用
//

import Foundation
import simd
@testable import FocusTimer

nonisolated struct GimbalScenario {
    enum Step {
        case unfold
        case send(TimerEvent)
        /// 跳到当前阶段结束前几秒（中间不取画面）
        case nearEnd(Double)
        /// 往前走几秒，一边取画面；到点自动进入下一段
        case run(Double)
    }

    let work: Int, rest: Int
    var completed = 1
    var autoLoop = true
    let steps: [Step]

    private var config: SessionConfig {
        SessionConfig(presetID: UUID(uuidString: "00000000-0000-0000-0000-000000000001"), presetName: "测试", workSeconds: work, restSeconds: rest)
    }

    /// 每帧调用一次 body；离开始多少秒、画面
    func play(framesPerSecond fps: Double = 30, from origin: Double = 800_000_000, reduceMotion: Bool = false, _ body: (Double, GimbalFrame) -> Void) {
        var today = completed, t = origin
        var story = GimbalStory(session: .idle(phase: .work, config: config), completed: today, at: t)
        let settings = EngineSettings(autoLoop: autoLoop)

        func send(_ event: TimerEvent, at t: Double) {
            let (next, effects) = FocusTimerEngine.reduce(story.session, event, now: Date(timeIntervalSinceReferenceDate: t), settings: settings)
            today += effects.count { if case .record(let draft) = $0 { draft.outcome == .completed } else { false } }
            story.change(to: next, completedToday: today, at: t)
        }

        for step in steps {
            switch step {
            case .unfold: story.unfold(at: t)
            case .send(let event): send(event, at: t)
            case .nearEnd(let left):
                if let end = story.session.endDate?.timeIntervalSinceReferenceDate { t = max(t, end - left) }
            case .run(let seconds):
                let start = t
                for i in 1...max(1, Int((seconds * fps).rounded())) {
                    t = start + Double(i) / fps
                    if let end = story.session.endDate?.timeIntervalSinceReferenceDate, end <= t { send(.tick, at: t) }
                    body(t - origin, story.frame(at: t, reduceMotion: reduceMotion))
                }
            }
        }
    }

    // MARK: - 对照数据（Fixtures/gimbal-locked.json）的写法

    /// 四个环的朝向各取一列就能定下来，再加三颗珠子的位置和不透明度
    static func numbers(_ frame: GimbalFrame) -> [Double] {
        let pose = frame.pose
        return [pose.outer.columns.2, pose.middle.columns.2, pose.inner.columns.2, pose.gem.columns.1].flatMap { [$0.x, $0.y, $0.z] }
            + [frame.minuteBead, frame.secondBead, frame.roundBead, frame.beadOpacity.x, frame.beadOpacity.y, frame.beadOpacity.z]
    }

    /// 每根齿一个字母：变色中也只记要变成的颜色
    static func letters(_ frame: GimbalFrame) -> String { frame.teeth.map { ["b", "d", "o", "O", "g", "G"][$0.to.rawValue] }.joined() }

    /// 每隔几帧抽一帧
    static func stride(reduceMotion: Bool) -> Int { reduceMotion ? 211 : 53 }

    // MARK: - 锁定用的几段

    private static let presets = [(1500, 300), (3000, 600), (90, 61), (60, 60), (95, 61), (150, 90), (3600, 600), (5400, 600), (7259, 3659)]

    /// 展开、开始、暂停继续、到点进休息、休息到点、跳过、重置
    private static let tour: [Step] = [
        .unfold, .run(3), .send(.start), .run(7), .send(.pause), .run(2), .send(.resume), .run(3),
        .nearEnd(4), .run(9), .nearEnd(4), .run(9), .send(.skip), .run(3), .send(.start), .run(6), .send(.reset), .run(3)
    ]

    /// 专注和休息都不少于 1 分钟的预设：这些画面不能变
    static let locked: [GimbalScenario] = presets.flatMap { work, rest in
        [GimbalScenario(work: work, rest: rest, steps: tour), GimbalScenario(work: work, rest: rest, completed: 2, autoLoop: false, steps: tour)]
    }
}
