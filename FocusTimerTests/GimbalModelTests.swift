//
//  GimbalModelTests.swift
//  FocusTimerTests
//
//  三环万向架的网格、颜色贴图和布光：不渲染也能查出的错误
//

import CoreGraphics
import Foundation
import SwiftUI
import Testing
import simd
@testable import FocusTimer

struct GimbalModelTests {
    private typealias Model = DesignTokens.Gimbal.Model

    private var meshes: [(name: String, mesh: GimbalMesh)] {
        let teeth = GimbalMesh.teeth()
        var gold = GimbalMesh(), pins = GimbalMesh()
        gold.addHoops(Model.inner)
        gold.addBosses(.middle, inside: true)
        gold.addBosses(.gem, inside: false)
        pins.addPins(.outer)
        return [("rails", .rails(Model.outer)), ("gold", gold), ("pins", pins), ("ball", .ball(radius: Model.middle.ballRadius)),
                ("rim", teeth.rim), ("fill", teeth.fill), ("gem", .gem())]
    }

    /// 法线是单位长度，三角形的正面和法线同侧（反了会被剔除，看起来像缺了一块）
    @Test func meshesAreWellFormed() {
        for (name, mesh) in meshes {
            #expect(mesh.positions.count == mesh.normals.count && mesh.positions.count == mesh.uvs.count, "\(name)")
            #expect(mesh.indices.count % 3 == 0 && mesh.indices.allSatisfy { Int($0) < mesh.positions.count }, "\(name)")
            #expect(mesh.normals.allSatisfy { abs(length($0) - 1) < 1e-3 }, "\(name) 的法线")
            var flipped = 0
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                let ids = (0..<3).map { Int(mesh.indices[i + $0]) }, p = ids.map { mesh.positions[$0] }
                let face = cross(p[1] - p[0], p[2] - p[0])
                // 球的两极有面积为零的三角形
                if length(face) > 1e-9, dot(face, ids.map { mesh.normals[$0] }.reduce(.zero, +)) < 0 { flipped += 1 }
            }
            #expect(flipped == 0, "\(name) 有 \(flipped) 个三角形朝里")
        }
    }

    @Test func gemFitsInsideTheInnerRing() {
        let farthest = GimbalMesh.gem().positions.map { length($0) }.max() ?? 0
        #expect(farthest > Float(Model.gemRadius) * 0.95)
        #expect(Double(farthest) < Model.inner.inner - Model.inner.halfWidth)
    }

    /// 贴图每列一根齿：变色中点两种颜色都压到黑
    @Test func toothTextureFollowsTheBlend() throws {
        let palette = GimbalPalette(colorScheme: .dark)
        let blends: [GimbalToothBlend] = [.steady(.blank), .steady(.focusElapsed), .init(from: .blank, to: .focusElapsed, progress: 0.5)]
        let images = try #require(palette.toothImages(blends))
        #expect(images.base.width == 3 && images.base.height == GimbalMesh.ToothRow.allCases.count)
        func pixel(_ image: CGImage, column: Int, row: GimbalMesh.ToothRow) throws -> [UInt8] {
            let data = try #require(image.dataProvider?.data as Data?)
            let offset = row.rawValue * image.bytesPerRow + column * 4
            return Array(data[offset..<offset + 3])
        }
        #expect(try pixel(images.base, column: 0, row: .light).contains { $0 > 100 })
        #expect(try pixel(images.base, column: 1, row: .light) == [0, 0, 0])
        #expect(try pixel(images.glow, column: 1, row: .light)[0] > 200)
        #expect(try pixel(images.base, column: 2, row: .light) == [0, 0, 0])
        #expect(try pixel(images.glow, column: 2, row: .light) == [0, 0, 0])
    }

    /// 黑曜石的环境图里不能有主灯，否则转到正好映出它时会突然闪白
    @Test func gemLightingLeavesOutTheKeyLight() throws {
        func brightest(_ kind: GimbalEnvironment.Kind) throws -> Float16 {
            let data = try #require(GimbalEnvironment(kind: kind, isDark: true).image()?.dataProvider?.data as Data?)
            return data.withUnsafeBytes { $0.bindMemory(to: Float16.self).max() ?? 0 }
        }
        #expect(try brightest(.main) > 50)
        #expect(try brightest(.gem) < 12)
    }
}
