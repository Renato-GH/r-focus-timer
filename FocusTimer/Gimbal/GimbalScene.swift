//
//  GimbalScene.swift
//  FocusTimer
//
//  三环万向架的 RealityKit 场景。同一材质的零件合成一个网格，整个仪器十几次绘制；
//  每帧只改四个支点的朝向、三颗珠子的位置，齿变色时才换颜色贴图
//

import CoreGraphics
import Metal
import RealityKit
import os
import simd
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
final class GimbalScene {
    private typealias Model = DesignTokens.Gimbal.Model
    private typealias Look = DesignTokens.Gimbal.Material

    let root = Entity()
    let camera = Entity()
    private(set) var triangleCount = 0

    private let palette: GimbalPalette
    private var hubs: [Entity] = []
    private var beads: [(entity: Entity, radius: Double)] = []
    private var toothTextures: (base: TextureResource, glow: TextureResource)?
    private var shownTeeth: [GimbalToothBlend] = []
    private var shownOpacity = SIMD3<Double>(repeating: 1)

    init(palette: GimbalPalette, teeth: [GimbalToothBlend]) async throws {
        self.palette = palette
        // 动作坐标是 z 朝上，RealityKit 是 y 朝上
        root.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))

        var lights: [GimbalEnvironment.Kind: Entity] = [:]
        for (kind, resource) in try await GimbalEnvironment.resources(isDark: palette.isDark) {
            let light = Entity()
            light.components.set(ImageBasedLightComponent(source: .single(resource)))
            root.addChild(light)
            lights[kind] = light
        }

        hubs = (0..<4).map { _ in Entity() }
        hubs.forEach { root.addChild($0) }

        func add(_ mesh: GimbalMesh, _ material: PhysicallyBasedMaterial, to hub: Int, named name: String,
                 light: GimbalEnvironment.Kind = .main) async throws -> Entity {
            try Task.checkCancellation()
            let entity = ModelEntity(mesh: try await mesh.resource(named: name), materials: [material])
            entity.name = name
            if let light = lights[light] { entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: light)) }
            hubs[hub].addChild(entity)
            triangleCount += mesh.triangleCount
            return entity
        }

        let gold = Self.material(palette.gold, Look.gold), steel = Self.material(palette.steel, Look.steel)

        // 外环：钢轨、金箍、轴座
        _ = try await add(.rails(Model.outer), Self.material(palette.outerRing, Look.outerRing), to: 0, named: "outer rails", light: .outerRing)
        var outerGold = GimbalMesh()
        outerGold.addHoops(Model.outer)
        outerGold.addBosses(.outer, inside: false)
        _ = try await add(outerGold, gold, to: 0, named: "outer gold")

        // 中环：紫轨、金箍、两头的轴座和轴销
        _ = try await add(.rails(Model.middle), Self.material(palette.middleRing, Look.middleRing), to: 1, named: "middle rails")
        var middleGold = GimbalMesh(), middleSteel = GimbalMesh()
        middleGold.addHoops(Model.middle)
        middleGold.addBosses(.outer, inside: true)
        middleGold.addBosses(.middle, inside: false)
        middleSteel.addPins(.outer)
        _ = try await add(middleGold, gold, to: 1, named: "middle gold")
        _ = try await add(middleSteel, steel, to: 1, named: "middle pins")

        // 内环：全金
        var innerGold = GimbalMesh.rails(Model.inner), innerSteel = GimbalMesh()
        innerGold.addHoops(Model.inner)
        innerGold.addBosses(.middle, inside: true)
        innerGold.addBosses(.gem, inside: true)
        innerGold.addBosses(.gem, inside: false)
        innerSteel.addPins(.middle)
        innerSteel.addPins(.gem)
        _ = try await add(innerGold, gold, to: 2, named: "inner gold")
        _ = try await add(innerSteel, steel, to: 2, named: "inner pins")

        let gem = try await add(.gem(), Self.material(palette.obsidian, Look.obsidian), to: 3, named: "obsidian", light: .gem)
        gem.orientation = simd_quatf(angle: Float(GimbalMotion.radians(Model.gemMountAngle)), axis: SIMD3(1, 0, 0))

        // 珠子
        for (hub, ring, color, surface, name) in [
            (0, Model.outer, palette.emerald, Look.emerald, "minute bead"),
            (1, Model.middle, palette.pearl, Look.pearl, "round bead"),
            (2, Model.inner, palette.amethyst, Look.amethyst, "second bead"),
        ] {
            let entity = try await add(.ball(radius: ring.ballRadius), Self.material(color, surface), to: hub, named: name)
            beads.append((entity, ring.trackRadius))
        }

        // 齿
        if let images = palette.toothImages(teeth) {
            let options = TextureResource.CreateOptions(semantic: .color, compression: .none, mipmapsMode: .none)
            let textures = (base: try await TextureResource(image: images.base, options: options),
                            glow: try await TextureResource(image: images.glow, options: options))
            toothTextures = textures
            shownTeeth = teeth
            let mesh = GimbalMesh.teeth()
            var rim = Self.material(.one, Look.toothRim)
            rim.baseColor = .init(tint: .white, texture: Self.exact(textures.base))
            // 自发光是颜色加贴图，不是相乘
            rim.emissiveColor = .init(color: .black, texture: Self.exact(textures.glow))
            rim.emissiveIntensity = Float(Look.glowRange)
            _ = try await add(mesh.rim, rim, to: 0, named: "tooth rims")
            var fill = Self.material(.one, palette.isDark ? Look.toothFill.dark : Look.toothFill.light)
            fill.baseColor = .init(tint: .white, texture: Self.exact(textures.base))
            fill.emissiveColor = .init(color: .black, texture: Self.exact(textures.glow))
            fill.emissiveIntensity = Float(Look.glowRange)
            _ = try await add(mesh.fill, fill, to: 0, named: "tooth fills")
        }

        // 镜头固定
        typealias Camera = DesignTokens.Gimbal.Camera
        var lens = PerspectiveCameraComponent(near: Float(Camera.near), far: Float(Camera.far),
                                              fieldOfViewInDegrees: Float(2 * atan(Camera.halfFieldTangent) * 180 / .pi))
        lens.fieldOfViewOrientation = .vertical
        camera.components.set(lens)
        camera.components.set(ToneMappingComponent(toeStrength: Camera.toe.strength, toeLength: Camera.toe.length,
                                                   shoulderStrength: Camera.shoulder.strength, shoulderLength: Camera.shoulder.length,
                                                   shoulderAngle: Camera.shoulder.angle))
        camera.transform = Transform(rotation: Self.rotation(simd_double3x3(GimbalMotion.right, GimbalMotion.up, GimbalMotion.view)),
                                     translation: SIMD3<Float>(GimbalMotion.view * Camera.distance))
        root.addChild(camera)
    }

    /// 换成某一时刻的画面
    func apply(_ frame: GimbalFrame) {
        for (hub, matrix) in zip(hubs, frame.pose.all) { hub.orientation = Self.rotation(matrix) }
        let degrees = [90 - 6 * frame.minuteBead, 90 - frame.roundBead, 90 - 6 * frame.secondBead]
        for (bead, angle) in zip(beads, degrees) {
            let a = GimbalMotion.radians(angle)
            bead.entity.position = SIMD3<Float>(SIMD3(cos(a), sin(a), 0) * bead.radius)
        }
        if frame.beadOpacity != shownOpacity {
            for (index, bead) in beads.enumerated() {
                let opacity = frame.beadOpacity[index == 0 ? 0 : index == 1 ? 2 : 1]
                // 平时不挂这个组件，免得走半透明绘制
                if opacity < 1 { bead.entity.components.set(OpacityComponent(opacity: Float(opacity))) } else { bead.entity.components.remove(OpacityComponent.self) }
            }
            shownOpacity = frame.beadOpacity
        }
        if frame.teeth != shownTeeth, let textures = toothTextures, let images = palette.toothImages(frame.teeth) {
            let options = TextureResource.CreateOptions(semantic: .color, compression: .none, mipmapsMode: .none)
            do {
                try textures.base.replace(withImage: images.base, options: options)
                try textures.glow.replace(withImage: images.glow, options: options)
                shownTeeth = frame.teeth
            } catch {
                Logger.focusTimer("gimbal").error("Tooth texture update failed: \(error)")
            }
        }
    }

    // MARK: - 材质

    private static func rotation(_ matrix: simd_double3x3) -> simd_quatf {
        let q = simd_quatd(matrix)
        return simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.y), iz: Float(q.imag.z), r: Float(q.real))
    }

    private static func material(_ linear: SIMD3<Double>, _ surface: Look.Surface) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: platformColor(linear))
        material.metallic = .init(floatLiteral: surface.metallic)
        material.roughness = .init(floatLiteral: surface.roughness)
        material.specular = .init(floatLiteral: surface.specular)
        if surface.clearcoat > 0 {
            material.clearcoat = .init(floatLiteral: surface.clearcoat)
            material.clearcoatRoughness = .init(floatLiteral: surface.clearcoatRoughness)
        }
        return material
    }

    private static func platformColor(_ linear: SIMD3<Double>) -> PhysicallyBasedMaterial.Color {
        let space = CGColorSpace(name: CGColorSpace.linearSRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let color = CGColor(colorSpace: space, components: [linear.x, linear.y, linear.z, 1]) else { return .white }
        #if os(macOS)
        return NSColor(cgColor: color) ?? .white
        #else
        return UIColor(cgColor: color)
        #endif
    }

    /// 一格一色，不能插值
    private static func exact(_ texture: TextureResource) -> MaterialParameters.Texture {
        let sampler = MTLSamplerDescriptor()
        sampler.minFilter = .nearest
        sampler.magFilter = .nearest
        return .init(texture, sampler: .init(sampler))
    }
}
