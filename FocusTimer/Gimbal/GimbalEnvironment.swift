//
//  GimbalEnvironment.swift
//  FocusTimer
//
//  布光：把天空渐变和几盏面光源画成一张 HDR 全景图，金属和宝石靠反射它显出形状。
//  外环多两盏轮廓光；黑曜石不能被主灯直接照到（转到正好映出主灯时会突然闪白），单独用一张
//

import CoreGraphics
import Foundation
import RealityKit
import simd

nonisolated struct GimbalEnvironment: Sendable {
    private typealias Tokens = DesignTokens.Gimbal.Light

    enum Kind: CaseIterable, Sendable {
        case main, outerRing, gem
    }

    let kind: Kind
    let isDark: Bool

    /// 朝某个方向看到的面光源：radiance 是亮度
    private struct Patch {
        let direction: SIMD3<Double>, x: SIMD3<Double>, y: SIMD3<Double>
        /// 在单位距离上的半宽、半高
        let half: SIMD2<Double>
        let radiance: SIMD3<Double>
        let minimumCosine: Double
    }

    private var patches: [Patch] {
        let gain = isDark ? Tokens.lampGain.dark : Tokens.lampGain.light
        func lamp(_ lamp: Tokens.Lamp, gain: Double) -> Patch {
            let area = Double.pi / 4 * lamp.size.x * lamp.size.y
            return patch(lamp.position, half: lamp.size / 2 / length(lamp.position),
                         radiance: lamp.tint * (lamp.power * gain / (.pi * area)))
        }
        switch kind {
        case .main, .outerRing:
            let lamps = [Tokens.key, Tokens.strip, Tokens.low, Tokens.rim, Tokens.kick].map { lamp($0, gain: gain) }
            // 轮廓光只在深色外观里用
            return lamps + (kind == .outerRing && isDark ? Tokens.outerRim.map { lamp($0, gain: Tokens.outerRimGain) } : [])
        case .gem:
            let half = tan(GimbalMotion.radians(Tokens.cardHalfAngle))
            return [lamp(Tokens.low, gain: gain)] + Tokens.gemCards.map {
                patch($0.direction, half: SIMD2(half, half), radiance: ($0.isWarm ? Tokens.cardTint.warm : Tokens.cardTint.cool) * ($0.radiance * Tokens.cardGain))
            }
        }
    }

    private func patch(_ position: SIMD3<Double>, half: SIMD2<Double>, radiance: SIMD3<Double>) -> Patch {
        let direction = normalize(position)
        let y = normalize(SIMD3<Double>(0, 0, 1) - direction * direction.z)
        let reach = max(half.x, half.y) * 1.1
        return Patch(direction: direction, x: cross(y, direction), y: y, half: half, radiance: radiance,
                     minimumCosine: 1 / (1 + reach * reach).squareRoot())
    }

    private func sky(_ direction: SIMD3<Double>, axis: SIMD3<Double>) -> SIMD3<Double> {
        let position = (dot(direction, axis) + 1) / 2, stops = Tokens.skyStops
        let next = stops.firstIndex { $0.position >= position } ?? stops.count - 1
        let a = stops[max(0, next - 1)], b = stops[next]
        let level = b.position > a.position ? a.level + (b.level - a.level) * (position - a.position) / (b.position - a.position) : b.level
        return (isDark ? Tokens.skyTint.dark : Tokens.skyTint.light) * (level * (isDark ? Tokens.skyGain.dark : Tokens.skyGain.light) * (kind == .gem ? Tokens.gemSkyGain : 1))
    }

    /// 全景图里 (u, v) 对应的方向，换到动作坐标（z 朝上）
    static func direction(u: Double, v: Double) -> SIMD3<Double> {
        let azimuth = (u - 0.5) * 2 * .pi, polar = v * .pi
        return SIMD3(sin(polar) * sin(azimuth), sin(polar) * cos(azimuth), cos(polar))
    }

    func image() -> CGImage? {
        let height = Tokens.mapHeight, width = height * 2
        let patches = patches
        let axis = normalize(GimbalMotion.up + Tokens.skyLean)
        let soft = Double.pi / Double(height)
        var pixels = [Float16](repeating: 1, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let d = Self.direction(u: (Double(column) + 0.5) / Double(width), v: (Double(row) + 0.5) / Double(height))
                var color = sky(d, axis: axis)
                for patch in patches {
                    let c = dot(d, patch.direction)
                    guard c > patch.minimumCosine else { continue }
                    let p = SIMD2(dot(d, patch.x), dot(d, patch.y)) / c / patch.half
                    // 边缘留一个像素的过渡
                    let distance = (length(p) - 1) * min(patch.half.x, patch.half.y)
                    color += patch.radiance * GimbalMotion.clamp(0.5 - distance / soft)
                }
                let offset = (row * width + column) * 4
                pixels[offset] = Float16(color.x)
                pixels[offset + 1] = Float16(color.y)
                pixels[offset + 2] = Float16(color.z)
            }
        }
        let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB), let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: width * 8, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
                                                | CGBitmapInfo.byteOrder16Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// 三张图各自独立，同时生成
    @MainActor static func resources(isDark: Bool) async throws -> [Kind: EnvironmentResource] {
        async let main = GimbalEnvironment(kind: .main, isDark: isDark).resource()
        async let outerRing = GimbalEnvironment(kind: .outerRing, isDark: isDark).resource()
        async let gem = GimbalEnvironment(kind: .gem, isDark: isDark).resource()
        return try await [.main: main, .outerRing: outerRing, .gem: gem].compactMapValues { $0 }
    }

    @MainActor private func resource() async throws -> EnvironmentResource? {
        let environment = self
        guard let image = await Task.detached(priority: .userInitiated, operation: { environment.image() }).value else { return nil }
        return try await EnvironmentResource(equirectangular: image,
                                             options: .init(samplingQuality: .normal, specularCubeDimension: Tokens.cubeSize, compression: .none))
    }
}
