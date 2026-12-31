//
//  GimbalPlaceholder.swift
//  FocusTimer
//
//  场景加载时的占位图：按模型尺寸画出展开前的样子（三环平放在同一平面，外面一圈齿），
//  加载完淡出，正好接上展开的第一帧
//

import SwiftUI

struct GimbalPlaceholder: View {
    /// 只用到珠子的位置和齿
    let frame: GimbalFrame

    @Environment(\.colorScheme) private var colorScheme

    private typealias Model = DesignTokens.Gimbal.Model
    private typealias Camera = DesignTokens.Gimbal.Camera
    private typealias Tokens = DesignTokens.Gimbal.Placeholder

    var body: some View {
        let palette = GimbalPalette(colorScheme: colorScheme)
        Canvas { context, size in
            let scale = min(size.width, size.height) / 2 / (Camera.distance * Camera.halfFieldTangent)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)

            for (index, blend) in frame.teeth.enumerated() {
                let tooth = index.isMultiple(of: Model.longToothEvery) ? Model.longTooth : Model.shortTooth
                Self.rotated(context, Double(index) / Double(Model.toothCount))
                    .fill(Self.outline(tooth), with: .color(Self.toothColor(palette, blend.to)))
            }
            for (ring, color) in [(Model.outer, palette.outerRing), (Model.middle, palette.middleRing), (Model.inner, palette.gold)] {
                for radius in [ring.inner, ring.outer] {
                    context.stroke(Self.circle(radius), with: .color(Self.color(color * Tokens.metal)), lineWidth: ring.halfWidth * 2)
                }
                for k in 0..<ring.hoops {
                    Self.rotated(context, Double(k) / Double(ring.hoops))
                        .fill(Path(CGRect(x: -ring.hoopWidth / 2, y: -ring.outer, width: ring.hoopWidth, height: ring.outer - ring.inner)),
                              with: .color(Self.color(palette.gold * Tokens.metal)))
                }
            }
            context.fill(Self.circle(Model.gemRadius), with: .color(Self.color(palette.obsidian)))
            for (ring, turn, color) in [(Model.outer, frame.minuteBead / 60, palette.emerald), (Model.middle, frame.roundBead / 360, palette.pearl),
                                        (Model.inner, frame.secondBead / 60, palette.amethyst)] {
                Self.rotated(context, turn).fill(Self.circle(ring.ballRadius, y: -ring.trackRadius), with: .color(Self.color(color * Tokens.bead)))
            }
        }
        .accessibilityHidden(true)
    }

    /// 从 12 点顺时针转 turn 圈
    private static func rotated(_ context: GraphicsContext, _ turn: Double) -> GraphicsContext {
        var copy = context
        copy.rotate(by: .degrees(360 * turn))
        return copy
    }

    private static func circle(_ radius: Double, y: Double = 0) -> Path {
        Path(ellipseIn: CGRect(x: -radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    /// 指向 12 点的一根齿
    private static func outline(_ tooth: Model.Tooth) -> Path {
        let shoulder = tooth.root + (tooth.tip - tooth.root) * Model.toothShoulder, foot = tooth.width * Model.toothRootWidth
        return Path { path in
            path.addLines([CGPoint(x: -foot, y: -tooth.root), CGPoint(x: -tooth.width / 2, y: -shoulder), CGPoint(x: 0, y: -tooth.tip),
                           CGPoint(x: tooth.width / 2, y: -shoulder), CGPoint(x: foot, y: -tooth.root)])
            path.closeSubpath()
        }
    }

    /// 自发光加上反光的平均亮度
    private static func toothColor(_ palette: GimbalPalette, _ tooth: GimbalTooth) -> Color {
        guard let look = palette.teeth[tooth] else { return .clear }
        return color(look.glow * DesignTokens.Gimbal.Material.glow(tooth).light + look.base * (palette.isDark ? Tokens.toothDark : Tokens.toothLight))
    }

    private static func color(_ linear: SIMD3<Double>) -> Color {
        Color(.sRGBLinear, red: linear.x, green: linear.y, blue: linear.z)
    }
}
