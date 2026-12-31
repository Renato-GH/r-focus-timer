//
//  GimbalPalette.swift
//  FocusTimer
//
//  三环万向架的颜色：从资源目录读出，转成线性值给材质和齿的颜色贴图用
//

import CoreGraphics
import SwiftUI
import simd

nonisolated struct GimbalPalette: Equatable, Sendable {
    /// 一种齿的颜色：反光底色、自发光（亮面、暗面、包边）、包边底色
    struct Tooth: Equatable, Sendable {
        var base = SIMD3<Double>.zero
        var glow = SIMD3<Double>.zero
        var shade = SIMD3<Double>.zero
        var rim = SIMD3<Double>.zero
        var spill = SIMD3<Double>.zero
    }

    var isDark: Bool
    var gold, steel, outerRing, middleRing, emerald, pearl, amethyst, obsidian: SIMD3<Double>
    var teeth: [GimbalTooth: Tooth]

    @MainActor init(colorScheme: ColorScheme) {
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        func linear(_ resource: ColorResource) -> SIMD3<Double> {
            let c = Color(resource).resolve(in: environment)
            return SIMD3(Double(c.linearRed), Double(c.linearGreen), Double(c.linearBlue))
        }
        isDark = colorScheme == .dark
        gold = linear(.Gimbal.gold)
        steel = linear(.Gimbal.steel)
        outerRing = linear(.Gimbal.outerRing)
        middleRing = linear(.Gimbal.middleRing)
        emerald = linear(.Gimbal.emerald)
        pearl = linear(.Gimbal.pearl)
        amethyst = linear(.Gimbal.amethyst)
        obsidian = linear(.Gimbal.obsidian)

        func planned(_ base: ColorResource, _ glow: ColorResource, _ rim: ColorResource) -> Tooth {
            Tooth(base: linear(base), glow: linear(glow), shade: linear(glow), rim: linear(rim))
        }
        teeth = [
            .blank: planned(.Gimbal.blankBase, .Gimbal.blankGlow, .Gimbal.blankRim),
            .blankDimmed: planned(.Gimbal.blankDimmedBase, .Gimbal.blankDimmedGlow, .Gimbal.blankDimmedRim),
            .focusPlanned: planned(.Gimbal.focusPlannedBase, .Gimbal.focusPlannedGlow, .Gimbal.focusPlannedRim),
            .restPlanned: planned(.Gimbal.restPlannedBase, .Gimbal.restPlannedGlow, .Gimbal.restPlannedRim),
            // 亮齿只发光，不反光
            .focusElapsed: Tooth(glow: linear(.Gimbal.focusElapsedGlow), shade: linear(.Gimbal.focusElapsedShade), rim: linear(.Gimbal.focusElapsedRim)),
            .restElapsed: Tooth(glow: linear(.Gimbal.restElapsedGlow), shade: linear(.Gimbal.restElapsedShade), rim: linear(.Gimbal.restElapsedRim)),
        ]
    }

    // MARK: - 齿的颜色贴图

    /// 每根齿一列，行见 GimbalMesh.ToothRow。base 是反光底色，glow 是自发光（除以 glowRange）
    func toothImages(_ blends: [GimbalToothBlend]) -> (base: CGImage, glow: CGImage)? {
        let width = blends.count, rows = GimbalMesh.ToothRow.allCases
        var base = [UInt8](repeating: 255, count: width * rows.count * 4), glow = base
        for (i, blend) in blends.enumerated() {
            let weights = blend.weights
            var colors = Tooth()
            for (state, weight) in [(blend.from, weights.from), (blend.to, weights.to)] where weight > 0 {
                guard let look = teeth[state] else { continue }
                let strength = DesignTokens.Gimbal.Material.glow(state)
                colors.base += look.base * weight
                colors.glow += look.glow * weight * strength.light
                colors.shade += look.shade * weight * strength.shade
                colors.rim += look.rim * weight
                colors.spill += look.rim * weight * strength.light * DesignTokens.Gimbal.Material.rimSpill
            }
            for row in rows {
                let (b, g): (SIMD3<Double>, SIMD3<Double>) = switch row {
                case .rim: (colors.rim, colors.spill)
                case .light: (colors.base, colors.glow)
                case .shade: (colors.base, colors.shade)
                }
                let offset = (row.rawValue * width + i) * 4
                for channel in 0..<3 {
                    base[offset + channel] = Self.encode(b[channel])
                    glow[offset + channel] = Self.encode(g[channel] / DesignTokens.Gimbal.Material.glowRange)
                }
            }
        }
        guard let baseImage = Self.image(base, width: width, height: rows.count),
              let glowImage = Self.image(glow, width: width, height: rows.count) else { return nil }
        return (baseImage, glowImage)
    }

    /// 线性值 → sRGB 字节
    private static func encode(_ linear: Double) -> UInt8 {
        let v = min(max(linear, 0), 1)
        return UInt8((v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255 + 0.5)
    }

    private static func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
