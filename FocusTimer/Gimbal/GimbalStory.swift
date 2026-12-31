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
        /// 这一段从哪个转角开始转。不足 1 分钟的阶段到点时停在半路，下一段直接从那里接着转；其余都从图标姿态开始
        var origin = Turns.zero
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
        /// 减弱动态效果时停到什么时候：下一段很短就只够淡入，不和它的第 1 秒挤在一起
        let stillUntil: Double
        /// 那时三颗珠子停在的位置
        var stillCells: [Double] = []
        var until: Double
    }

    /// 一套预设在外齿上占几根
    private struct Plan: Equatable, Sendable {
        let focus: Int, rest: Int
        /// 一根齿代表几秒：专注和休息都不足 1 分钟时是 1 秒，否则是 1 分钟
        let unit: Int
        /// 专注不写记录时，珍珠不往前走
        let counts: Bool

        init(_ config: SessionConfig) {
            unit = config.isShort(.work) && config.isShort(.rest) ? 1 : 60
            focus = config.seconds(for: .work) / unit
            // 不足 1 分钟的休息也占一根；专注总有 12 点那一根
            rest = max(1, config.seconds(for: .rest) / unit)
            counts = config.recordsFocus
        }
    }

    /// 到点后的收尾：先停一下，再滚回 12 点。下一段很短时一起加快，尽量不占过它的一半
    private struct Closing {
        let hold: Double
        private let pace: Double

        /// cells：要滚回去的各颗珠子走了几格
        init(cells: [Double], next: ActiveSession) {
            let longest = cells.map(M.rollDuration).max() ?? 0
            pace = next.isRunning ? min(1, Double(next.plannedSeconds) / 2 / (Tokens.arriveHold + longest)) : 1
            // 至少够变一次颜色
            hold = max(Tokens.arriveHold * pace, Tokens.toothFade)
        }

        func roll(_ cells: Double) -> Double { max(M.rollDuration(steps: cells) * pace, abs(cells) / Tokens.rollFastest) }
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
        /// 到点后先停多久，算在 duration 里
        var hold = 0.0
        var end: Double { start + duration }

        func value(at t: Double) -> Double {
            let since = t - start, roll = duration - hold
            let afterHold = 1 - M.ease((since - hold) / max(roll, .ulpOfOne))
            switch path {
            case .roll(let from):
                return from * (1 - M.ease(since / duration))
            case .step(let from):
                return from * (1 - M.smooth(since / duration))
            case .minuteArrival(let minutes, let whole, let sign):
                return sign * M.minuteBeadArriving(since, minutes: minutes, whole: whole, hold: hold, roll: roll)
            case .secondArrival(let cells, let sign):
                let landed = cells + M.secondBeadArriving(since, hold: hold)
                return sign * (since < hold ? landed : cells * afterHold)
            case .roundArrival(let from, let step):
                let step = step * (1 - M.smooth(since / min(Tokens.minuteStep, hold)))
                return since < hold ? from - step : from * afterHold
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
            next.completed = missed ? completedToday : old.completed + (old.session.phase == .work && old.session.config.recordsFocus ? 1 : 0)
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
            next.origin = .zero
        }
        if session.isIdle, old.session.isIdle, Plan(session.config) != Plan(old.session.config) {
            next.reveal = time
            next.ending = nil
        } else if !session.isIdle {
            next.reveal = nil
        }

        if let arrival {
            arrive(from: old, into: &next, end: arrival, at: time)
        } else {
            glide(from: old, into: &next, sameRun: sameRun, at: time)
        }

        if let arrival, time - arrival > Tokens.arriveHold {
            // 过后才知道到点了（从后台回来）：直接是现在的样子，不从旧画面淡过来
            chapters = []
        }
        // 变色要往回看一小段，1 秒前正在用的那一章也要留着
        if let kept = chapters.lastIndex(where: { $0.start <= time - 1 }) { chapters.removeFirst(kept) }
        chapters.append(next)
    }

    /// 自然到点则返回到点时刻
    private static func arrival(from old: ActiveSession, to new: ActiveSession, at time: Double) -> Double? {
        guard case .running(let phase, _, _, let endDate, _, _) = old else { return nil }
        let end = endDate.timeIntervalSinceReferenceDate
        guard end <= time, new.phase == phase.next || new.phaseStart.map({ $0 >= endDate }) ?? false else { return nil }
        return end
    }

    private func arrive(from old: Chapter, into next: inout Chapter, end: Double, at time: Double) {
        let total = old.session.plannedSeconds, plan = Plan(old.session.config)
        // 按分钟、按秒的预设都一样算，这里的「分钟」是外齿的一格
        let minutes = total / plan.unit, whole = total % plan.unit == 0 && minutes > 0, sign = Self.sign(old.session.phase)
        // 正好整圈时绿珠已经在 12 点，不用滚
        let steps = minutes % DesignTokens.Gimbal.Model.toothCount
        let rest = Double(total % 60), cells = rest > 30 ? rest - 60 : rest
        let closing = Closing(cells: [Double(steps), cells], next: next.session), hold = closing.hold
        let roll = steps == 0 ? 0 : closing.roll(Double(steps))
        let isNextShort = next.session.isRunning && next.session.config.isShort(next.session.phase)
        let bead = BeadOffset(path: .minuteArrival(minutes: minutes, whole: whole, sign: sign), start: end, duration: hold + roll, hold: hold)
        next.minuteOffsets.append(bead)
        next.ending = Ending(stage: Self.stage(old.session.phase), plan: plan, laps: minutes - steps, bead: bead,
                             holdUntil: end + hold, stillUntil: end + (isNextShort ? Tokens.toothFade : hold),
                             stillCells: [sign * Double(minutes), sign * Double(total % 60), Self.round(old, minutes: Double(minutes))],
                             until: end + hold + roll)

        if old.session.config.isShort(old.session.phase) {
            // 停在半路。过后才知道到点了就不用接，直接从图标姿态算起
            if time - end <= Tokens.arriveHold { connectRings(from: old, into: &next, isNextShort: isNextShort, at: time) }
        } else if let unfold = old.unfold {
            // 到点时三环正好走满整圈，展开没完也接得上
            next.unfold = (unfold.start, .zero)
        }

        next.secondOffsets.append(BeadOffset(path: .secondArrival(cells: cells, sign: sign), start: end,
                                             duration: hold + (cells == 0 ? 0 : closing.roll(cells)), hold: hold))

        let target = base(next, at: max(end, next.start)).round
        let gap = M.shortest(Self.round(old, minutes: Double(minutes)) - target)
        let step = whole ? Self.round(old, minutes: Double(minutes)) - Self.round(old, minutes: Double(minutes - 1)) : 0
        next.roundOffsets.append(BeadOffset(path: .roundArrival(from: gap, step: step), start: end,
                                            duration: hold + closing.roll(Double(steps)), hold: hold))
    }

    /// 不足 1 分钟的阶段到点了，三环停在半路：下一段也这么短就从这里接着转，否则走近路回到图标姿态
    private func connectRings(from old: Chapter, into next: inout Chapter, isNextShort: Bool, at time: Double) {
        if isNextShort {
            next.origin = base(old, at: time).turns.combined(base(next, at: time).turns, -)
        } else {
            moveRings(from: old, into: &next, sameRun: false, at: time)
        }
    }

    /// 三环从旧状态的转角走近路并到新状态上，返回用多久
    @discardableResult
    private func moveRings(from old: Chapter, into next: inout Chapter, sameRun: Bool, at time: Double) -> Double {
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
        return back
    }

    /// 其他变化：差多少，就在相应的时长里归零多少
    private func glide(from old: Chapter, into next: inout Chapter, sameRun: Bool, at time: Double) {
        let back = moveRings(from: old, into: &next, sameRun: sameRun, at: time)
        let a = base(old, at: time), b = base(next, at: time)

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
                                 holdUntil: .infinity, stillUntil: .infinity, until: until)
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
        guard plan.counts else { return M.roundBead(stage: .focus, completed: chapter.completed, minutes: 0, focus: plan.focus, rest: plan.rest) }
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

    private func minuteClock(_ chapter: Chapter, at t: Double) -> Double {
        beadClock(chapter, at: t, unit: Double(Plan(chapter.session.config).unit), step: Tokens.minuteStep)
    }
    private func secondClock(_ chapter: Chapter, at t: Double) -> Double { beadClock(chapter, at: t, unit: 1, step: Tokens.secondStep) }

    private func base(_ chapter: Chapter, at t: Double) -> Base {
        guard !chapter.session.isIdle else { return Base(round: Self.round(chapter, minutes: 0)) }
        let total = Double(chapter.session.plannedSeconds), e = Self.elapsed(chapter.session, at: t), sign = Self.sign(chapter.session.phase)
        let phase = chapter.session.isPaused ? M.resting(elapsed: e, total: total) : M.phase(elapsed: e, total: total)
        let minute = M.minuteBead(elapsed: minuteClock(chapter, at: t), unit: Double(Plan(chapter.session.config).unit))
        return Base(turns: M.turns(sign * phase).combined(chapter.origin, +), minute: sign * minute, second: sign * M.secondBead(elapsed: secondClock(chapter, at: t)),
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
            return M.teeth(focus: plan.focus, rest: plan.rest, stage: Self.stage(session.phase),
                           lit: M.litCount(elapsed: minuteClock(chapter, at: t), unit: Double(plan.unit)))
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
        if let ending = chapter.ending, !ending.stillCells.isEmpty, t < ending.stillUntil { return ending.stillCells }
        guard !session.isIdle else { return [0, 0, Self.round(chapter, minutes: 0)] }
        let e = Self.elapsed(session, at: t), sign = Self.sign(session.phase)
        let minutes = (e / Double(Plan(session.config).unit)).rounded(.down)
        return [sign * minutes, sign * e.rounded(.down), Self.round(chapter, minutes: minutes)]
    }

    private func stillTeeth(at t: Double) -> [GimbalTooth] {
        var chapter = chapter(at: t)
        // 不滚动，所以也没有「跟着绿珠熄」；到点仍先停一下
        if let ending = chapter.ending, ending.stillUntil == .infinity || t >= ending.stillUntil { chapter.ending = nil }
        chapter.reveal = nil
        var still = self
        still.chapters = [chapter]
        return still.teeth(at: t)
    }
}
