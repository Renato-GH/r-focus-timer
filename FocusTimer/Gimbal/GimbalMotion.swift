//
//  GimbalMotion.swift
//  FocusTimer
//
//  三环万向架的动作规则：画面只由「计时状态 + 时刻」算出，不依赖上一帧。
//  全部是纯函数，时间从参数传入，不读系统时钟。
//
//  角度为度，时间为秒。坐标：x 向右，y 朝里，z 朝上。
//  环的矩阵按列存（ex, ey, n）：ey 指向该环的 12 点，n 是法线。
//

import Foundation
import simd

/// 一根齿的状态。暗色 = 这套预设的安排，亮色 = 当前阶段已走的部分
nonisolated enum GimbalTooth: Int, CaseIterable, Sendable {
    /// 蓝：没有安排
    case blank
    /// 压暗的蓝：休息时没有安排的部分
    case blankDimmed
    /// 暗橙：专注时长
    case focusPlanned
    /// 亮橙：专注已走
    case focusElapsed
    /// 暗薄荷绿：休息时长
    case restPlanned
    /// 亮薄荷绿：休息已走
    case restElapsed
}

/// 外环、中环、内环、黑曜石的朝向
nonisolated struct GimbalPose: Equatable, Sendable {
    var outer: simd_double3x3
    var middle: simd_double3x3
    var inner: simd_double3x3
    var gem: simd_double3x3

    var all: [simd_double3x3] { [outer, middle, inner, gem] }
}

nonisolated enum GimbalMotion {
    private typealias Tokens = DesignTokens.Gimbal.Motion

    /// 阶段；等待时齿只显示安排
    enum Stage: Sendable {
        case idle, focus, rest
    }

    /// 四个相对图标姿态的转角：外环晃动、中环、内环、黑曜石自转
    struct Turns: Equatable, Sendable {
        var wobble = 0.0
        var middle = 0.0
        var inner = 0.0
        var gem = 0.0

        static let zero = Turns()
        var values: [Double] { [wobble, middle, inner, gem] }

        func combined(_ other: Turns, _ body: (Double, Double) -> Double) -> Turns {
            Turns(wobble: body(wobble, other.wobble), middle: body(middle, other.middle),
                  inner: body(inner, other.inner), gem: body(gem, other.gem))
        }
    }

    // MARK: - 数学

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
    static func clamp(_ x: Double, _ low: Double = 0, _ high: Double = 1) -> Double { max(low, min(high, x)) }

    /// 两头静止的缓动
    static func ease(_ x: Double) -> Double {
        let u = clamp(x)
        return u * u * u * (u * (6 * u - 15) + 10)
    }

    static func smooth(_ x: Double) -> Double {
        let u = clamp(x)
        return u * u * (3 - 2 * u)
    }

    /// p 绕单位轴转 degrees 度（右手方向）
    static func turn(_ axis: SIMD3<Double>, _ degrees: Double, _ p: SIMD3<Double>) -> SIMD3<Double> {
        let c = cos(radians(degrees)), s = sin(radians(degrees))
        return p * c + cross(axis, p) * s + axis * (dot(axis, p) * (1 - c))
    }

    // MARK: - 视线

    /// 指向镜头
    static let view = SIMD3(0, -cos(radians(Tokens.viewElevation)), sin(radians(Tokens.viewElevation)))
    /// 画面的右和上
    static let right = SIMD3<Double>(1, 0, 0)
    static let up = cross(view, right)
    private static let toward = right * cos(radians(Tokens.azimuth)) + up * sin(radians(Tokens.azimuth))
    private static let side = cross(view, toward)

    // MARK: - 姿态

    /// 外环法线 + 中环角 + 内环角 + 黑曜石自转角 → 四个矩阵。中环、内环的 12 点都在两环之间的轴上
    static func rings(normal n1: SIMD3<Double>, middle: Double, inner: Double, gem: Double) -> GimbalPose {
        // 外环不自转，12 点始终在画面正上方
        let ey = normalize(cross(n1, right))
        let axis12 = cross(ey, n1)
        let n2 = turn(axis12, middle, n1)
        let axis23 = cross(n2, axis12)
        let n3 = turn(axis23, inner, n2)
        let gemAxis = cross(axis23, n3)
        return GimbalPose(
            outer: simd_double3x3(axis12, ey, n1),
            middle: simd_double3x3(cross(axis23, n2), axis23, n2),
            inner: simd_double3x3(gemAxis, axis23, n3),
            gem: simd_double3x3(gemAxis, turn(gemAxis, gem, axis23), turn(gemAxis, gem, n3))
        )
    }

    /// 四个转角全为 0（或整圈）时就是图标姿态
    static func pose(_ turns: Turns) -> GimbalPose {
        let cone = radians(Tokens.tilt - Tokens.wobble), a = radians(Tokens.wobble), w = radians(turns.wobble)
        let center = view * cos(cone) + toward * sin(cone)
        let e1 = toward * cos(cone) - view * sin(cone)
        let normal = normalize(center * cos(a) + (e1 * cos(w) + side * sin(w)) * sin(a))
        return rings(normal: normal, middle: Tokens.middleAngle + turns.middle,
                     inner: Tokens.innerAngle + turns.inner, gem: turns.gem)
    }

    static let iconPose = pose(.zero)

    /// 减去 reference 里的整圈，走近路
    static func near(_ angle: Double, _ reference: Double) -> Double {
        angle - 360 * (reference / 360).rounded(.toNearestOrEven)
    }

    /// 减去整圈，落在 -180 到 180 度
    static func shortest(_ angle: Double) -> Double { near(angle, angle) }

    /// 相位（秒）→ 四个转角
    static func turns(_ phase: Double) -> Turns {
        Turns(wobble: 360 * phase / Tokens.outerPeriod, middle: 360 * phase / Tokens.middlePeriod,
              inner: 360 * phase / Tokens.innerPeriod, gem: 360 * phase / Tokens.gemPeriod)
    }

    /// 走时中的姿态：专注 phase > 0，休息 phase < 0（整套倒转）
    static func running(_ phase: Double) -> GimbalPose { pose(turns(phase)) }

    /// 启动展开：外、中、内依次打开，接到相位 phase 的姿态。
    /// 没在计时传 0，就是图标姿态；正在计时则 phase 随时间走，startPhase 是启动那一刻的相位
    static func unfold(_ t: Double, phase: Double = 0, startPhase: Double? = nil) -> GimbalPose {
        unfold(t, now: turns(phase), start: turns(startPhase ?? phase))
    }

    /// 展开时各环走的近路：以启动那一刻的角度为准去掉整圈
    static func unfoldingTurns(_ now: Turns, start: Turns) -> Turns {
        Turns(wobble: shortest(now.wobble),
              middle: near(now.middle + Tokens.middleAngle, start.middle + Tokens.middleAngle) - Tokens.middleAngle,
              inner: near(now.inner + Tokens.innerAngle, start.inner + Tokens.innerAngle) - Tokens.innerAngle,
              gem: near(now.gem, start.gem))
    }

    static func unfold(_ t: Double, now: Turns, start: Turns) -> GimbalPose {
        func progress(_ part: (start: Double, duration: Double)) -> Double { ease((t - part.start) / part.duration) }

        let end = pose(now).outer.columns.2, open = unfoldingTurns(now, start: start)
        let axis = cross(view, end)
        let full = asin(clamp(length(axis))) * 180 / .pi
        let inner = progress(Tokens.unfoldInner)
        return rings(
            normal: turn(normalize(axis), full * progress(Tokens.unfoldOuter), view),
            middle: (open.middle + Tokens.middleAngle) * progress(Tokens.unfoldMiddle),
            inner: (open.inner + Tokens.innerAngle) * inner,
            gem: open.gem * inner
        )
    }

    // MARK: - 时间 → 相位

    /// 已走 elapsed 秒、总长 total 秒 → 相位。时长不是整分钟时微调转速，让到点时仍停在图标姿态；
    /// 不足 1 分钟就按真实时间转，到点时停在哪算哪
    static func phase(elapsed e: Double, total: Double) -> Double {
        guard total > 0 else { return 0 }
        let ramp = ramp(total)
        // 从静止追上真实时间，最快 1.33 倍
        func catchUp(_ x: Double) -> Double {
            let u = x / ramp
            return ramp * (2 * u * u - u * u * u)
        }
        let q: Double
        if e < ramp {
            q = catchUp(max(0, e))
        } else if total - e < ramp {
            q = total - catchUp(max(0, total - e))
        } else {
            q = e
        }
        return q * travel(total) / total
    }

    /// 加速、减速各占多久：时长太短时各占一半，不重叠
    private static func ramp(_ total: Double) -> Double { min(Tokens.ramp, total / 2) }

    /// 到点时的相位：时长取整到分钟，三环按它走满整圈；不足 1 分钟就是时长本身
    private static func travel(_ total: Double) -> Double {
        total < Double(SessionConfig.shortPhaseLimit) ? total : max(1, (total / 60).rounded(.toNearestOrEven)) * 60
    }

    /// 相位此刻走得多快（和真实时间之比）
    static func speed(elapsed e: Double, total: Double) -> Double {
        guard total > 0 else { return 0 }
        let u = clamp(min(e, total - e) / ramp(total))
        return (4 * u - 3 * u * u) * travel(total) / total
    }

    /// 在 e 秒按下暂停，滑行后停在的相位
    static func resting(elapsed e: Double, total: Double) -> Double {
        phase(elapsed: e, total: total) + speed(elapsed: e, total: total) * Tokens.coast / 2
    }

    /// 暂停后 since 秒的已走时间：滑行一小段后停住
    static func paused(at e: Double, since: Double) -> Double {
        let u = clamp(since / Tokens.coast)
        return e + Tokens.coast * (u - u * u / 2)
    }

    /// 继续后 since 秒；e 是当前真实的已走时间，滑行时长过后与它重合
    static func resumed(at e: Double, since: Double) -> Double {
        let u = clamp(since / Tokens.coast)
        return e + Tokens.coast / 2 * (1 - u) * (1 - u)
    }

    /// 重置、跳过：从相位 phase 出发，四个转角各走近路回到图标姿态。
    /// 跳过后下一段已经在走时，next 传它的相位，两者叠加
    static func settle(from phase: Double, after t: Double, next: Double = 0) -> GimbalPose {
        let k = 1 - ease(t / settleDuration(from: phase))
        return pose(turns(phase).combined(turns(next)) { near($0, $0) * k + $1 })
    }

    static func settleDuration(from phase: Double) -> Double { settleDuration(of: turns(phase)) }

    static func settleDuration(of turns: Turns) -> Double {
        let farthest = turns.values.map { abs(shortest($0)) }.max() ?? 0
        return clamp(Tokens.settle.factor * farthest.squareRoot(), Tokens.settle.min, Tokens.settle.max)
    }

    /// 绿珠滚回 12 点的时长
    static func rollDuration(steps: Double) -> Double {
        clamp(Tokens.roll.factor * abs(steps).squareRoot(), Tokens.roll.min, Tokens.roll.max)
    }

    // MARK: - 珠子（格数，每格 6 度，顺时针为正）

    /// 到整数才走一格，走 duration（与 x 同单位）
    static func stepped(_ x: Double, duration: Double) -> Double {
        let n = x.rounded(.down)
        return n < 1 ? n : n - 1 + smooth((x - n) / duration)
    }

    /// 绿珠格数，一格 unit 秒；休息时取负（逆时针）
    static func minuteBead(elapsed: Double, unit: Double = 60) -> Double { stepped(elapsed / unit, duration: Tokens.minuteStep / unit) }

    /// 紫珠格数；休息时取负
    static func secondBead(elapsed: Double) -> Double { stepped(elapsed, duration: Tokens.secondStep) }

    /// 到点后 t 秒的绿珠格数（minutes 是刚走完的整分钟数）：走完最后一格，停一下，滚回 12 点。休息时取负。
    /// 时长带零头秒数时 whole = false：最后一格早已走完，只停一下。
    /// hold、roll 是停多久、滚多久，下一段很短时会缩短
    static func minuteBeadArriving(_ t: Double, minutes: Int, whole: Bool = true, hold: Double = Tokens.arriveHold, roll: Double? = nil) -> Double {
        if t < hold {
            return whole ? Double(minutes - 1) + smooth(t / min(Tokens.minuteStep, hold)) : Double(minutes)
        }
        let steps = Double(minutes % DesignTokens.Gimbal.Model.toothCount)
        return steps * (1 - ease((t - hold) / max(roll ?? rollDuration(steps: steps), .ulpOfOne)))
    }

    /// 到点后紫珠先走完第 60 格，停在 12 点
    static func secondBeadArriving(_ t: Double, hold: Double = Tokens.arriveHold) -> Double {
        smooth(t / min(Tokens.secondStep, hold)) - 1
    }

    /// 珍珠顺时针度数。completed 是当天已完成的专注次数，minutes 是本阶段已走分钟。
    /// 每轮 90 度，专注被跳过时终点也对
    static func roundBead(stage: Stage, completed: Int, minutes: Double, focus: Int, rest: Int) -> Double {
        let position = stage == .focus ? minutes : minutes - Double(rest)
        return 90 * Double(completed) + 90 * position / Double(max(1, focus + rest))
    }

    // MARK: - 齿

    /// focus、rest 为分钟数；lit 为已亮根数；spread 为预告色铺到第几根
    static func teeth(focus: Int, rest: Int, stage: Stage = .idle, lit: Int = 0, spread: Double = .infinity) -> [GimbalTooth] {
        let count = DesignTokens.Gimbal.Model.toothCount
        // 超过一圈会重叠，只标当前阶段，免得数错
        let fitsBoth = focus + rest <= count
        var focus = focus, lit = lit
        if stage == .focus, lit > count, focus > count {
            // 第二圈：重新从 12 点点亮，只标剩下的。到点时正好整圈就保持整圈亮着
            let laps = min(lit - 1, focus - 1) / count * count
            focus -= laps
            lit -= laps
        }
        var result = [GimbalTooth](repeating: stage == .rest ? .blankDimmed : .blank, count: count)
        if stage != .rest || fitsBoth {
            for i in 0..<max(0, min(focus, count - 1) + 1) where Double(i) <= spread {
                result[i] = .focusPlanned
            }
        }
        if stage == .rest || fitsBoth {
            for k in 1..<max(1, min(rest, count - 1) + 1)
            where Double(k) <= spread && (stage == .rest || result[count - k] != .focusPlanned) {
                result[count - k] = .restPlanned
            }
        }
        for k in 0..<max(0, lit) {
            switch stage {
            case .focus: result[k % count] = .focusElapsed
            case .rest: result[(count - k % count) % count] = .restElapsed
            case .idle: break
            }
        }
        return result
    }

    /// 已亮根数，一根 unit 秒：12 点那根一开始就亮；之后绿珠走到六成时亮下一根
    static func litCount(elapsed e: Double, unit: Double = 60) -> Int {
        let minute = (e / unit).rounded(.down)
        let arrived = minute == 0 || e - unit * minute >= Tokens.minuteStep * Tokens.lightAtFraction
        return Int(minute) + (arrived ? 1 : 0)
    }
}
