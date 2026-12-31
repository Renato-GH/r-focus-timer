//
//  GimbalRenderer.swift
//  FocusTimer
//
//  把某一时刻的画面画到一张 Metal 贴图上。用 RealityRenderer 而不是 RealityView：
//  画不画、什么时候画都由调用方决定，停下来就完全不占 GPU
//

import CoreGraphics
import Metal
import RealityKit

@MainActor
final class GimbalRenderer {
    /// RealityKit 按 Display P3 输出，图层要用同一个色彩空间，否则颜色发灰
    static let colorSpace = CGColorSpace(name: CGColorSpace.displayP3)
    static let pixelFormat = MTLPixelFormat.bgra8Unorm_srgb

    let scene: GimbalScene
    private let renderer: RealityRenderer

    init(palette: GimbalPalette, teeth: [GimbalToothBlend]) async throws {
        scene = try await GimbalScene(palette: palette, teeth: teeth)
        renderer = try RealityRenderer()
        renderer.entities.append(scene.root)
        renderer.activeCamera = scene.camera
        renderer.cameraSettings.antialiasing = .multisample4X
        // 曲线由镜头上的 ToneMappingComponent 给
        renderer.cameraSettings.isToneMappingEnabled = true
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: 0))
    }

    /// onScheduled 在命令提交给 GPU 后调用（可以上屏了），onComplete 在画完后调用
    func draw(_ frame: GimbalFrame, to texture: any MTLTexture, deltaTime: Double,
              onScheduled: (@Sendable () -> Void)? = nil, onComplete: (@Sendable () -> Void)? = nil) throws {
        scene.apply(frame)
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        try renderer.updateAndRender(deltaTime: deltaTime, cameraOutput: output,
                                     whenScheduled: { _ in onScheduled?() }, onComplete: { _ in onComplete?() })
    }
}
