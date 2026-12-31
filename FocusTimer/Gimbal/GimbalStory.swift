//
//  GimbalStory.swift
//  FocusTimer
//
//  计时状态 → 三环画面。记下每次状态变化的时刻，任意时刻的画面都由此算出，不依赖上一帧。
//
//  状态变化时，新旧两套规则在那一刻会差一段（转角、珠子格数），这段差值按各自的时长归零；
//  几次变化挨得近时差值直接相加，所以怎么打断都不会跳。
//
//  时刻一律用 Date 的参考时间秒数。
//

import Foundation

nonisolated struct GimbalStory: Sendable {
    private typealias M = GimbalMotion
    private typealias Tokens = DesignTokens.Gimbal.Motion
    private typealias Turns = GimbalMotion.Turns

    /// 从一次状态变化到下一次之间
    private struct Chapter: Sendable {
        var start: Double
        var session: ActiveSession
        /// 当天已完成的专注次数；计时中不变，跨过零点等到空闲再归零
        var completed: Int
        /// 按下暂停的时刻；启动时就已暂停则为空
        var pausedAt: Double?
        /// 继续之前停在的已走秒数
        var resumedFrom: Double?
        var unfold: (start: Double, turns: Turns)?
        /// 预告色从 12 点铺开的起点
        var reveal: Double?
        var ending: Ending?
        var ringOffsets: [RingOffset] = []
        var minuteOffsets: [BeadOffset] = []
        var secondOffsets: [BeadOffset] = []
        var roundOffsets: [BeadOffset] = []
    }

    /// 刚结束的那一段：齿跟着绿珠往回熄，之后才换成新状态的样子
    private struct Ending: Sendable {
        let stage: M.Stage
        let plan: Plan
        /// 绿珠滚回时脚下已经走满的整圈（根）
        let laps: Int
        let bead: BeadOffset
        /// 到点后先停住的截止时刻；重置、跳过时就是变化那一刻
        let holdUntil: Double
        var until: Double
    }

    /// 一套预设的整分钟数
    private struct Plan: Equatable, Sendable {
        let focus: Int, rest: Int
        init(_ config: SessionConfig) {
            focus = config.seconds(for: .work) / 60
            rest = config.seconds(for: .rest) / 60
        }
    }

    private struct RingOffset: Sendable {
        let turns: Turns
        let start: Double, duration: Double
        /// 暂停、继续时按滑行归零，其余用两头静止的缓动
        let coasts: Bool
        var end: Double { start + duration }

        func value(at t: Double) -> Turns {
            let u = M.clamp((t - start) / duration)
            let k = coasts ? (1 - u) * (1 - u) : 1 - M.ease(u)
            return turns.combined(.zero) { a, _ in a * k }
        }
    }

    private struct BeadOffset: Sendable {
        enum Path: Sendable {
            case roll(Double)
            /// 暂停或继续正好赶在走格途中
            case step(Double)
            /// 到点：绿珠走完最后一格，停住，再滚回
            case minuteArrival(minutes: Int, whole: Bool, sign: Double)
            /// 到点：紫珠走完最后一格；时长带零头时还要再滚回
            case secondArrival(cells: Double, sign: Double)
            /// 到点：珍珠随绿珠走完这一段，多出来的差值再归零
            case roundArrival(from: Double, step: Double)
        }
        let path: Path
        let start: Double, duration: Double
        var end: Double { start + duration }

        func value(at t: Double) -> Double {
            let since = t - start
            let afterHold = 1 - M.ease((since - Tokens.arriveHold) / max(duration - Tokens.arriveHold, .ulpOfOne))
            switch path {
            case .roll(let from):
                return from * (1 - M.ease(since / duration))
            case .step(let from):
                return from * (1 - M.smooth(since / duration))
            case .minuteArrival(let minutes, let whole, let sign):
                return sign * M.minuteBeadArriving(since, minutes: minutes, whole: whole)
            case .secondArrival(let cells, let sign):
                let landed = cells + M.secondBeadArriving(since)
                return sign * (since < Tokens.arriveHold ? landed : cells * afterHold)
            case .roundArrival(let from, let step):
                return since < Tokens.arriveHold ? from - step * (1 - M.smooth(since / Tokens.minuteStep)) : from * afterHold
            }
        }
    }

    private var chapters: [Chapter]

    init(session: ActiveSession, completed: Int, at time: Double) {
        chapters = [Chapter(start: time, session: session, completed: completed)]
    }

    var session: ActiveSession { chapters[chapters.count - 1].session }

    // MARK: - 状态变化

    /// 从同一平面依次展开；预告色在快结束时铺开，正在计时则直接显示进度
    mutating func unfold(at time: Double) {
        let last = chapters[chapters.count - 1]
        // 之前还没显示过，没收完的动作不用接着做
        var chapter = Chapter(start: time, session: last.session, completed: last.completed)
        chapter.unfold = (time, base(chapter, at: time).turns)
        chapter.reveal = chapter.session.isIdle ? time + Tokens.unfold - Tokens.revealLead : nil
        chapters = [chapter]
    }

    /// completedToday 是当天已完成的专注次数，只在空闲、或在后台连着过了几段时采用
    mutating func change(to session: ActiveSession, completedToday: Int, at time: Double) {
        let old = chapters[chapters.count - 1]
        let arrival = Self.arrival(from: old.session, to: session, at: time)

        var next = old
        next.start = time
        next.session = session
        if session.isIdle {
            next.completed = completedToday
        } else if let arrival {
            // 在后台连着过了几段，就以记录为准
            let missed = session.phaseStart.map { $0.timeIntervalSinceReferenceDate > arrival + 1 } ?? false
            next.completed = missed ? completedToday : old.completed + (old.session.phase == .work ? 1 : 0)
        }
        guard session != old.session || next.completed != old.completed else { return }

        next.ringOffsets.removeAll { $0.end <= time }
        next.minuteOffsets.removeAll { $0.end <= time }
        next.secondOffsets.removeAll { $0.end <= time }
        next.roundOffsets.removeAll { $0.end <= time }
        if let ending = old.ending, ending.until <= time { next.ending = nil }

        let sameRun = session.phaseStart != nil && session.phaseStart == old.session.phaseStart && session.phase == old.session.phase
        if sameRun {
            next.pausedAt = session.isPaused ? time : nil
            next.resumedFrom = old.session.isPaused && session.isRunning ? Self.elapsed(old.session, at: time) : nil
        } else {
            next.pausedAt = nil
            next.resumedFrom = nil
        }
        if session.isIdle, old.session.isIdle, Plan(session.config) != Plan(old.session.config) {
            next.reveal = time
            next.ending = nil
        } else if !session.isIdle {
            next.reveal = nil
        }

        if let arrival {
            arrive(from: old, into: &next, at: arrival)
        } else {
            glide(from: old, into: &next, sameRun: sameRun, at: time)
        }

        if let arrival, time - arrival > Tokens.arriveHold {
            // 过后才知道到点了（从后台回来）：直接是现在的样子，不从旧画面淡过来
            chapters = []
        }
        // 变色要往回看一小段，旧的章节多留一会儿
        chapters.removeAll { $0.start < time - 1 && $0.start != old.start }
        chapters.append(next)
    }

    /// 自然到点则返回到点时刻
    private static func arrival(from old: ActiveSession, to new: ActiveSession, at time: Double) -> Double? {
        guard case .running(let phase, _, _, let endDate, _, _) = old else { return nil }
        let end = endDate.timeIntervalSinceReferenceDate
        guard end <= time, new.phase == phase.next || new.phaseStart.map({ $0 >= endDate }) ?? false else { return nil }
        return end
    }

    private func arrive(from old: Chapter, into next: inout Chapter, at end: Double) {
        let total = old.session.plannedSeconds, plan = Plan(old.session.config)
        let minutes = total / 60, whole = total % 60 == 0 && minutes > 0, sign = Self.sign(old.session.phase)
        // 正好整圈时绿珠已经在 12 点，不用滚
        let steps = minutes % DesignTokens.Gimbal.Model.toothCount
        let roll = steps == 0 ? 0 : M.rollDuration(steps: Double(steps))
        let bead = BeadOffset(path: .minuteArrival(minutes: minutes, whole: whole, sign: sign), start: end, duration: Tokens.arriveHold + roll)
        next.minuteOffsets.append(bead)
        next.ending = Ending(stage: Self.stage(old.session.phase), plan: plan, laps: minutes - steps, bead: bead,
                             holdUntil: end + Tokens.arriveHold, until: end + Tokens.arriveHold + roll)

        // 到点时三环正好走满整圈，展开没完也接得上
        if let unfold = old.unfold { next.unfold = (unfold.start, .zero) }

        let rest = Double(total % 60), cells = rest > 30 ? rest - 60 : rest
        next.secondOffsets.append(BeadOffset(path: .secondArrival(cells: cells, sign: sign), start: end,
                                             duration: Tokens.arriveHold + (cells == 0 ? 0 : M.rollDuration(steps: cells))))

        let target = base(next, at: max(end, next.start)).round
        let gap = M.shortest(Self.round(old, minutes: Double(minutes)) - target)
        let step = whole ? Self.round(old, minutes: Double(minutes)) - Self.round(old, minutes: Double(minutes - 1)) : 0
        next.roundOffsets.append(BeadOffset(path: .roundArrival(from: gap, step: step), start: end,
                                            duration: Tokens.arriveHold + M.rollDuration(steps: Double(steps))))
    }

    /// 其他变化：差多少，就在相应的时长里归零多少
    private func glide(from old: Chapter, into next: inout Chapter, sameRun: Bool, at time: Double) {
        let a = base(old, at: time), b = base(next, at: time)
        let rings: Turns
        if let unfold = old.unfold, time < unfold.start + Tokens.unfold {
            // 展开还没完：按展开时用的那条近路算，并把展开的参照换到新状态
            let from = a.turns.combined(old.ringOffsets.reduce(.zero) { $0.combined($1.value(at: time), +) }, +)
            let open = M.unfoldingTurns(from, start: unfold.turns)
            let kept = next.ringOffsets.reduce(Turns.zero) { $0.combined($1.value(at: time), +) }
            next.unfold = (unfold.start, b.turns)
            rings = open.combined(M.unfoldingTurns(b.turns, start: b.turns).combined(kept, +), -)
        } else {
            rings = a.turns.combined(b.turns, -).combined(.zero) { x, _ in M.shortest(x) }
        }
        let farthest = rings.values.map(abs).max() ?? 0
        let back = sameRun ? Tokens.coast : M.settleDuration(of: rings)
        if farthest > Self.negligible {
            next.ringOffsets.append(RingOffset(turns: rings, start: time, duration: back, coasts: sameRun))
        }

        guard !sameRun else {
            let minute = a.minute - b.minute, second = a.second - b.second
            if abs(minute) > Self.negligible { next.minuteOffsets.append(.init(path: .step(minute), start: time, duration: Tokens.minuteStep)) }
            if abs(second) > Self.negligible { next.secondOffsets.append(.init(path: .step(second), start: time, duration: Tokens.secondStep)) }
            return
        }

        // 重置、跳过：绿珠滚回 12 点，走满的整圈不用倒着滚
        let count = Double(DesignTokens.Gimbal.Model.toothCount)
        let laps = (abs(a.minute) / count).rounded(.down) * count
        let minute = a.minute - (a.minute < 0 ? -laps : laps) - b.minute
        let roll = M.rollDuration(steps: minute)
        let bead = BeadOffset(path: .roll(minute), start: time, duration: roll)
        if abs(minute) > Self.negligible { next.minuteOffsets.append(bead) }
        let second = M.shortest(6 * (a.second - b.second)) / 6
        if abs(second) > Self.negligible { next.secondOffsets.append(.init(path: .roll(second), start: time, duration: back)) }
        let round = M.shortest(a.round - b.round)
        if abs(round) > Self.negligible { next.roundOffsets.append(.init(path: .roll(round), start: time, duration: roll)) }

        guard !old.session.isIdle else { return }
        let until = time + max(back, roll)
        if var ending = next.ending {
            // 上一段还没收完又重置：接着收完它
            ending.until = max(ending.until, until)
            next.ending = ending
        } else {
            next.ending = Ending(stage: Self.stage(old.session.phase), plan: Plan(old.session.config), laps: Int(laps), bead: bead,
                                 holdUntil: .infinity, until: until)
        }
    }

    /// 小于这个的差值（度、格）看不出来
    private static let negligible = 0.01

    // MARK: - 各状态的基本画面

    private struct Base {
        var turns = Turns.zero
        var minute = 0.0, second = 0.0
        /// 珍珠的度数
        var round = 0.0
    }

    private static func sign(_ phase: Phase) -> Double { phase == .work ? 1 : -1 }
    private static func stage(_ phase: Phase) -> M.Stage { phase == .work ? .focus : .rest }

    private static func elapsed(_ session: ActiveSession, at t: Double) -> Double {
        let total = Double(session.plannedSeconds)
        return M.clamp(total - session.remaining(at: Date(timeIntervalSinceReferenceDate: t)), 0, total)
    }

    private static func round(_ chapter: Chapter, minutes: Double) -> Double {
        let plan = Plan(chapter.session.config)
        return M.roundBead(stage: stage(chapter.session.phase), completed: chapter.completed, minutes: minutes, focus: plan.focus, rest: plan.rest)
    }

    /// 珠子用的已走秒数：暂停时走完当前这格就停，继续后等真实时间追上
    private func beadClock(_ chapter: Chapter, at t: Double, unit: Double, step: Double) -> Double {
        let e = Self.elapsed(chapter.session, at: t)
        func finished(_ x: Double) -> Double { max(x, (x / unit).rounded(.down) * unit + step) }
        if chapter.session.isPaused {
            return chapter.pausedAt.map { min(e + max(0, t - $0), finished(e)) } ?? finished(e)
        }
        return chapter.resumedFrom.map { max(e, finished($0)) } ?? e
    }

    private func minuteClock(_ chapter: Chapter, at t: Double) -> Double { beadClock(chapter, at: t, unit: 60, step: Tokens.minuteStep) }
    private func secondClock(_ chapter: Chapter, at t: Double) -> Double { beadClock(chapter, at: t, unit: 1, step: Tokens.secondStep) }

    private func base(_ chapter: Chapter, at t: Double) -> Base {
        guard !chapter.session.isIdle else { return Base(round: Self.round(chapter, minutes: 0)) }
        let total = Double(chapter.session.plannedSeconds), e = Self.elapsed(chapter.session, at: t), sign = Self.sign(chapter.session.phase)
        let phase = chapter.session.isPaused ? M.resting(elapsed: e, total: total) : M.phase(elapsed: e, total: total)
        let minute = M.minuteBead(elapsed: minuteClock(chapter, at: t))
        return Base(turns: M.turns(sign * phase), minute: sign * minute, second: sign * M.secondBead(elapsed: secondClock(chapter, at: t)),
                    round: Self.round(chapter, minutes: minute))
    }

    private func chapter(at t: Double) -> Chapter { chapters.last { $0.start <= t } ?? chapters[0] }

    // MARK: - 齿

    private func teeth(at t: Double) -> [GimbalTooth] {
        let chapter = chapter(at: t), session = chapter.session, plan = Plan(session.config)
        if let ending = chapter.ending, t < ending.until {
            let behind = Int((abs(ending.bead.value(at: t)) + 0.4).rounded(.down)) + 1
            // 到点停住时绿珠走的是总格数，滚回时只剩零头
            let lit = t < ending.holdUntil && ending.holdUntil < .infinity ? behind : ending.laps + behind
            let teeth = M.teeth(focus: ending.plan.focus, rest: ending.plan.rest, stage: ending.stage, lit: lit)
            return t >= ending.holdUntil && session.phase == .rest ? Self.dimmed(teeth) : teeth
        }
        switch session {
        case .idle:
            let spread = chapter.reveal.map { t < $0 ? -1 : (t - $0) / Tokens.reveal * Double(max(plan.focus, plan.rest)) } ?? .infinity
            let teeth = M.teeth(focus: plan.focus, rest: plan.rest, spread: spread)
            // 下一段是休息
            return session.phase == .rest ? Self.dimmed(teeth) : teeth
        case .running, .paused:
            return M.teeth(focus: plan.focus, rest: plan.rest, stage: Self.stage(session.phase), lit: M.litCount(elapsed: minuteClock(chapter, at: t)))
        }
    }

    private static func dimmed(_ teeth: [GimbalTooth]) -> [GimbalTooth] { teeth.map { $0 == .blank ? .blankDimmed : $0 } }

    // MARK: - 画面

    func frame(at t: Double, reduceMotion: Bool = false) -> GimbalFrame {
        reduceMotion ? stillFrame(at: t) : movingFrame(at: t)
    }

    /// 这一刻之后画面还会变：计时中，或上一次变化还没收完
    func isMoving(at t: Double) -> Bool {
        let chapter = chapters[chapters.count - 1]
        if chapter.session.isRunning { return true }
        var end = max(chapter.start, chapter.ending?.until ?? 0)
        if let unfold = chapter.unfold { end = max(end, unfold.start + Tokens.unfold) }
        if let reveal = chapter.reveal { end = max(end, reveal + Tokens.reveal) }
        if let paused = chapter.pausedAt { end = max(end, paused + Tokens.coast) }
        end = chapter.ringOffsets.reduce(end) { max($0, $1.end) }
        end = (chapter.minuteOffsets + chapter.secondOffsets + chapter.roundOffsets).reduce(end) { max($0, $1.end) }
        // 最后一次变色、淡入淡出也要走完
        return t < end + Tokens.toothFade * 1.2
    }

    private func movingFrame(at t: Double) -> GimbalFrame {
        let chapter = chapter(at: t), base = base(chapter, at: t)
        let turns = chapter.ringOffsets.reduce(base.turns) { $0.combined($1.value(at: t), +) }
        let pose = if let unfold = chapter.unfold, t < unfold.start + Tokens.unfold {
            M.unfold(t - unfold.start, now: turns, start: unfold.turns)
        } else {
            M.pose(turns)
        }
        func sum(_ value: Double, _ offsets: [BeadOffset]) -> Double { offsets.reduce(value) { $1.end > t ? $0 + $1.value(at: t) : $0 } }
        return GimbalFrame(pose: pose, minuteBead: sum(base.minute, chapter.minuteOffsets), secondBead: sum(base.second, chapter.secondOffsets),
                           roundBead: sum(base.round, chapter.roundOffsets), teeth: GimbalFrame.blends(at: t) { teeth(at: $0) })
    }

    // MARK: - 减弱动态效果

    /// 三环停在图标姿态；珠子不滚动，从一格淡出、在另一格淡入
    private func stillFrame(at t: Double) -> GimbalFrame {
        let cells = GimbalFrame.fades(at: t) { cells(at: $0) }
        return GimbalFrame(pose: M.iconPose, minuteBead: cells[0].value, secondBead: cells[1].value, roundBead: cells[2].value,
                           beadOpacity: SIMD3(cells[0].opacity, cells[1].opacity, cells[2].opacity),
                           teeth: GimbalFrame.blends(at: t) { stillTeeth(at: $0) })
    }

    /// 绿珠、紫珠停在的格子，珍珠停在的度数
    private func cells(at t: Double) -> [Double] {
        let chapter = chapter(at: t), session = chapter.session
        if let ending = chapter.ending, ending.holdUntil < .infinity, t < ending.holdUntil, let last = chapters.last(where: { $0.session.isRunning && $0.start < chapter.start }) {
            let total = last.session.plannedSeconds, sign = Self.sign(last.session.phase)
            return [sign * Double(total / 60), sign * Double(total % 60), Self.round(last, minutes: Double(total / 60))]
        }
        guard !session.isIdle else { return [0, 0, Self.round(chapter, minutes: 0)] }
        let e = Self.elapsed(session, at: t), sign = Self.sign(session.phase), minutes = (e / 60).rounded(.down)
        return [sign * minutes, sign * e.rounded(.down), Self.round(chapter, minutes: minutes)]
    }

    private func stillTeeth(at t: Double) -> [GimbalTooth] {
        var chapter = chapter(at: t)
        // 不滚动，所以也没有「跟着绿珠熄」；到点仍先停一下
        if let ending = chapter.ending, ending.holdUntil == .infinity || t >= ending.holdUntil { chapter.ending = nil }
        chapter.reveal = nil
        var still = self
        still.chapters = [chapter]
        return still.teeth(at: t)
    }
}
