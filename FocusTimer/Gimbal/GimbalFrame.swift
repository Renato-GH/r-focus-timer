//
//  GimbalFrame.swift
//  FocusTimer
//
//  某一时刻的完整画面：三环姿态、珠子位置、60 根齿的颜色。渲染只读这一份
//

import Foundation

/// 一根齿正在从 from 变成 to，progress 0–1
nonisolated struct GimbalToothBlend: Equatable, Sendable {
    var from: GimbalTooth
    var to: GimbalTooth
    var progress: Double

    static func steady(_ tooth: GimbalTooth) -> GimbalToothBlend { .init(from: tooth, to: tooth, progress: 1) }

    /// 两种颜色的权重：前一半旧色暗下去，后一半新色亮起来。
    /// 蓝齿压暗和复原时几十根一起变，直接过渡，免得整圈闪一下黑
    var weights: (from: Double, to: Double) {
        if [from, to].allSatisfy({ $0 == .blank || $0 == .blankDimmed }) { return (1 - progress, progress) }
        return (GimbalMotion.clamp(1 - 2 * progress), GimbalMotion.clamp(2 * progress - 1))
    }
}

nonisolated struct GimbalFrame: Equatable, Sendable {
    var pose: GimbalPose
    /// 绿珠、紫珠格数（每格 6 度，顺时针为正）
    var minuteBead: Double
    var secondBead: Double
    /// 珍珠顺时针度数
    var roundBead: Double
    /// 绿珠、紫珠、珍珠的不透明度；只有减弱动态效果时才小于 1
    var beadOpacity = SIMD3<Double>(repeating: 1)
    var teeth: [GimbalToothBlend]

    /// 位置变化用淡入淡出：前一半在旧位置淡出，后一半在新位置淡入。
    /// 和变色一样往回看，找到最近一次变化
    static func fades(at t: Double, values: (Double) -> [Double]) -> [(value: Double, opacity: Double)] {
        let fade = DesignTokens.Gimbal.Motion.toothFade, samples = 12
        let current = values(t)
        var result = current.map { (value: $0, opacity: 1.0) }
        var pending = Set(current.indices)
        for k in 1...samples {
            guard !pending.isEmpty else { break }
            let past = values(t - fade * Double(k) / Double(samples))
            for i in pending where past[i] != current[i] {
                let progress = (Double(k) - 0.5) / Double(samples)
                result[i] = progress < 0.5 ? (past[i], 1 - 2 * progress) : (current[i], 2 * progress - 1)
                pending.remove(i)
            }
        }
        return result
    }

    /// 变色也由时刻算出：往回看一个变色时长，找到最近一次变化
    static func blends(at t: Double, teeth: (Double) -> [GimbalTooth]) -> [GimbalToothBlend] {
        let fade = DesignTokens.Gimbal.Motion.toothFade
        let samples = 12
        let current = teeth(t)
        var result = current.map(GimbalToothBlend.steady)
        var pending = Set(current.indices)
        for k in 1...samples {
            let age = fade * Double(k) / Double(samples)
            guard t - age >= 0, !pending.isEmpty else { break }
            let past = teeth(t - age)
            for i in pending where past[i] != current[i] {
                result[i] = GimbalToothBlend(from: past[i], to: current[i], progress: (age - fade / Double(samples * 2)) / fade)
                pending.remove(i)
            }
        }
        return result
    }
}
