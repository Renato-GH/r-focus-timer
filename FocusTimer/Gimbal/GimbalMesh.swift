//
//  GimbalMesh.swift
//  FocusTimer
//
//  三环万向架的网格：全部由尺寸常量算出，不带模型文件。
//  坐标同 GimbalMotion：每个环在自己的坐标里，x、y 在环面上，y 指向 12 点，z 是法线
//

import Foundation
import RealityKit
import simd

nonisolated struct GimbalMesh: Sendable {
    private(set) var positions: [SIMD3<Float>] = []
    private(set) var normals: [SIMD3<Float>] = []
    private(set) var uvs: [SIMD2<Float>] = []
    private(set) var indices: [UInt32] = []

    var triangleCount: Int { indices.count / 3 }

    @MainActor func resource(named name: String) async throws -> MeshResource {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.textureCoordinates = MeshBuffer(uvs)
        descriptor.primitives = .triangles(indices)
        return try await MeshResource(from: [descriptor])
    }

    // MARK: - 基本形状

    private mutating func vertex(_ p: SIMD3<Double>, _ n: SIMD3<Double>, uv: SIMD2<Float> = .zero) -> UInt32 {
        positions.append(SIMD3<Float>(p))
        normals.append(SIMD3<Float>(n))
        uvs.append(uv)
        return UInt32(positions.count - 1)
    }

    /// 平面多边形；顶点顺序不限，朝向由 outward 决定
    private mutating func polygon(_ points: [SIMD3<Double>], outward: SIMD3<Double>, uv: SIMD2<Float> = .zero) {
        var normal = SIMD3<Double>.zero
        for (i, p) in points.enumerated() { normal += cross(p, points[(i + 1) % points.count]) }
        normal = normalize(normal)
        let facesOut = dot(normal, outward) >= 0
        let ordered = facesOut ? points : points.reversed()
        let ids = ordered.map { vertex($0, facesOut ? normal : -normal, uv: uv) }
        for i in 1..<(ids.count - 1) { indices += [ids[0], ids[i], ids[i + 1]] }
    }

    /// 截面绕 z 轴转一圈。截面 (半径, 高) 逆时针排列；每段截面之间是硬边，沿圆周平滑
    private mutating func lathe(_ profile: [SIMD2<Double>], segments: Int, transform: simd_double4x4) {
        let rotation = simd_double3x3(transform.columns.0.xyz, transform.columns.1.xyz, transform.columns.2.xyz)
        for (i, a) in profile.enumerated() {
            let b = profile[(i + 1) % profile.count]
            // 没有倒角时会有重合的点；贴着轴心的那段没有面积
            if a == b || (a.x == 0 && b.x == 0) { continue }
            let edge = normalize(b - a)
            let first = UInt32(positions.count)
            for s in 0...segments {
                let angle = 2 * Double.pi * Double(s) / Double(segments)
                let c = cos(angle), d = sin(angle)
                let normal = rotation * SIMD3(edge.y * c, edge.y * d, -edge.x)
                for p in [a, b] {
                    _ = vertex((transform * SIMD4(p.x * c, p.x * d, p.y, 1)).xyz, normal)
                }
            }
            for s in 0..<UInt32(segments) {
                let k = first + 2 * s
                indices += [k, k + 2, k + 1, k + 1, k + 2, k + 3]
            }
        }
    }

    /// 带倒角的圆环带：半径 r0–r1，高 z0–z1
    private mutating func band(_ r0: Double, _ r1: Double, _ z0: Double, _ z1: Double, chamfer b: Double,
                               segments: Int, transform: simd_double4x4 = matrix_identity_double4x4) {
        lathe([SIMD2(r0, z0 + b), SIMD2(r0 + b, z0), SIMD2(r1 - b, z0), SIMD2(r1, z0 + b),
               SIMD2(r1, z1 - b), SIMD2(r1 - b, z1), SIMD2(r0 + b, z1), SIMD2(r0, z1 - b)],
              segments: segments, transform: transform)
    }

    /// 原点在 origin、z 轴朝 axis 的坐标系
    private static func frame(axis: SIMD3<Double>, origin: SIMD3<Double>) -> simd_double4x4 {
        let helper = abs(axis.z) < 0.9 ? SIMD3<Double>(0, 0, 1) : SIMD3<Double>(1, 0, 0)
        let x = normalize(cross(helper, axis)), y = cross(axis, x)
        return simd_double4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(axis, 0), SIMD4(origin, 1))
    }

    // MARK: - 部件

    typealias Model = DesignTokens.Gimbal.Model

    /// 内外两条细轨
    static func rails(_ ring: Model.Ring) -> GimbalMesh {
        var mesh = GimbalMesh()
        for radius in [ring.inner, ring.outer] {
            mesh.band(radius - ring.halfWidth, radius + ring.halfWidth, -ring.thickness / 2, ring.thickness / 2,
                      chamfer: Model.bandChamfer, segments: Model.bandSegments)
        }
        return mesh
    }

    /// 连接两条轨道的圆箍，滚珠从里面穿过
    mutating func addHoops(_ ring: Model.Ring) {
        let radius = (ring.outer - ring.inner) / 2
        for i in 0..<ring.hoops {
            let angle = Double.pi / 2 - 2 * Double.pi * Double(i) / Double(ring.hoops)
            let radial = SIMD3(cos(angle), sin(angle), 0), tangent = SIMD3(-sin(angle), cos(angle), 0)
            band(radius - Model.hoopHalfThickness, radius + Model.hoopHalfThickness, -ring.hoopWidth / 2, ring.hoopWidth / 2,
                 chamfer: Model.hoopChamfer, segments: Model.hoopSegments,
                 transform: Self.frame(axis: tangent, origin: radial * ring.trackRadius))
        }
    }

    /// 一处转轴两端的位置：内侧件的外缘、外侧件的内缘
    struct Axle {
        let axis: SIMD3<Double>
        let scale: Double
        let innerEdge: (low: Double, high: Double)
        let outerEdge: (low: Double, high: Double)
        /// 内侧件是环（有珠子经过，轴座要削薄）；黑曜石那头没有珠子
        let trimsInner: Bool

        /// 外环和中环之间
        static let outer = Axle(axis: SIMD3(1, 0, 0), scale: Model.axleScale.outer, inside: Model.middle, outside: Model.outer)
        /// 中环和内环之间
        static let middle = Axle(axis: SIMD3(0, 1, 0), scale: Model.axleScale.middle, inside: Model.inner, outside: Model.middle)
        /// 内环和黑曜石之间
        static let gem = Axle(
            axis: SIMD3(1, 0, 0), scale: Model.axleScale.gem,
            innerEdge: (Model.gemRadius - 0.10, Model.gemRadius + 0.012),
            outerEdge: (Model.inner.inner - Model.inner.halfWidth, Model.inner.inner + Model.inner.halfWidth), trimsInner: false)

        private init(axis: SIMD3<Double>, scale: Double, inside: Model.Ring, outside: Model.Ring) {
            self.init(axis: axis, scale: scale,
                      innerEdge: (inside.outer - inside.halfWidth, inside.outer + inside.halfWidth),
                      outerEdge: (outside.inner - outside.halfWidth, outside.inner + outside.halfWidth), trimsInner: true)
        }

        private init(axis: SIMD3<Double>, scale: Double, innerEdge: (low: Double, high: Double),
                     outerEdge: (low: Double, high: Double), trimsInner: Bool) {
            self.axis = axis
            self.scale = scale
            self.innerEdge = innerEdge
            self.outerEdge = outerEdge
            self.trimsInner = trimsInner
        }
    }

    mutating func addPins(_ axle: Axle) {
        let low = axle.innerEdge.low + Model.pinInset, high = axle.outerEdge.high - Model.pinInset
        for side in [axle.axis, -axle.axis] {
            band(0, Model.pinRadius * axle.scale, low, high, chamfer: 0, segments: Model.axleSegments,
                 transform: Self.frame(axis: side, origin: .zero))
        }
    }

    /// 轴座：inside 是装在内侧件上的那个，否则是装在外侧件上的
    mutating func addBosses(_ axle: Axle, inside: Bool) {
        let low = inside
            ? axle.innerEdge.low - Model.bossInnerOverhang + (axle.trimsInner ? Model.bossTrim : 0)
            : axle.outerEdge.low - Model.bossOuterOverhang
        let high = inside
            ? axle.innerEdge.high + Model.bossOuterOverhang
            : axle.outerEdge.high + Model.bossInnerOverhang - Model.bossTrim
        for side in [axle.axis, -axle.axis] {
            band(Model.bossBore, Model.bossRadius * axle.scale, low, high, chamfer: Model.bossChamfer * axle.scale,
                 segments: Model.axleSegments, transform: Self.frame(axis: side, origin: .zero))
        }
    }

    static func ball(radius: Double) -> GimbalMesh {
        var mesh = GimbalMesh()
        let columns = Model.ballSegments, rows = columns / 2
        for row in 0...rows {
            let polar = Double.pi * Double(row) / Double(rows)
            for column in 0...columns {
                let angle = 2 * Double.pi * Double(column) / Double(columns)
                let n = SIMD3(sin(polar) * cos(angle), sin(polar) * sin(angle), cos(polar))
                _ = mesh.vertex(n * radius, n)
            }
        }
        let stride = UInt32(columns + 1)
        for row in 0..<UInt32(rows) {
            for column in 0..<UInt32(columns) {
                let k = row * stride + column
                mesh.indices += [k, k + stride, k + 1, k + 1, k + stride, k + stride + 1]
            }
        }
        return mesh
    }

    // MARK: - 齿

    /// 每根齿在颜色贴图里占一列；行：包边、亮面、暗面
    enum ToothRow: Int, CaseIterable {
        case rim, light, shade
    }

    private static func toothUV(_ index: Int, _ row: ToothRow) -> SIMD2<Float> {
        SIMD2((Float(index) + 0.5) / Float(Model.toothCount), 1 - (Float(row.rawValue) + 0.5) / Float(ToothRow.allCases.count))
    }

    /// 60 根剑形齿：肩部最宽，金属包边，中间起棱。包边和填充各一个网格
    static func teeth() -> (rim: GimbalMesh, fill: GimbalMesh) {
        var rim = GimbalMesh(), fill = GimbalMesh()
        for i in 0..<Model.toothCount {
            let tooth = i % Model.longToothEvery == 0 ? Model.longTooth : Model.shortTooth
            let angle = Double.pi / 2 - 2 * Double.pi * Double(i) / Double(Model.toothCount)
            let along = SIMD2(cos(angle), sin(angle)), across = SIMD2(-sin(angle), cos(angle))
            func place(_ p: SIMD2<Double>, _ z: Double) -> SIMD3<Double> { SIMD3(along * p.x + across * p.y, z) }

            let w = tooth.width, k = tooth.rim, top = tooth.thickness / 2
            let length = tooth.tip - tooth.root, shoulder = tooth.root + length * Model.toothShoulder
            let rootHalf = w * Model.toothRootWidth
            let tipInset = k * length * (1 - Model.toothShoulder) / (w / 2) * 1.1
            let outline = [SIMD2(tooth.root, -rootHalf), SIMD2(shoulder, -w / 2), SIMD2(tooth.tip, 0),
                           SIMD2(shoulder, w / 2), SIMD2(tooth.root, rootHalf)]
            let inset = [SIMD2(tooth.root + k, -rootHalf + k * 0.8), SIMD2(shoulder, -w / 2 + k * 1.05), SIMD2(tooth.tip - tipInset, 0),
                         SIMD2(shoulder, w / 2 - k * 1.05), SIMD2(tooth.root + k, rootHalf - k * 0.8)]
            let bed = top - 0.05

            let rimUV = toothUV(i, .rim)
            let center = SIMD2(shoulder, 0)
            for j in outline.indices {
                let n = (j + 1) % outline.count
                let a = outline[j], b = outline[n], c = inset[j], d = inset[n]
                let out = place((a + b) / 2 - center, 0), up = SIMD3<Double>(0, 0, 1)
                rim.polygon([place(a, -top), place(b, -top), place(b, top - 0.045), place(a, top - 0.045)], outward: out, uv: rimUV)
                rim.polygon([place(a, top - 0.045), place(b, top - 0.045), place((b + d) / 2, top), place((a + c) / 2, top)], outward: up, uv: rimUV)
                rim.polygon([place((a + c) / 2, top), place((b + d) / 2, top), place(d, top - 0.03), place(c, top - 0.03)], outward: up, uv: rimUV)
                rim.polygon([place(c, top - 0.03), place(d, top - 0.03), place(d, bed), place(c, bed)], outward: -out, uv: rimUV)
            }

            let low = inset.map { place($0, bed) }
            let ridge = place(SIMD2(shoulder, 0), top + 0.012), foot = place(SIMD2(inset[0].x, 0), top)
            let light = toothUV(i, .light), shade = toothUV(i, .shade), up = SIMD3<Double>(0, 0, 1)
            fill.polygon([low[0], low[1], ridge, foot], outward: up, uv: shade)
            fill.polygon([low[1], low[2], ridge], outward: up, uv: shade)
            fill.polygon([low[2], low[3], ridge], outward: up, uv: light)
            fill.polygon([low[3], low[4], foot, ridge], outward: up, uv: light)
            fill.polygon([low[4], low[0], foot], outward: up, uv: light)
        }
        return (rim, fill)
    }

    // MARK: - 黑曜石

    /// 明亮式切面：六边台面、星面、风筝面、上腰面，上下对称，棱上带圆角
    static func gem() -> GimbalMesh {
        let slope = tan(GimbalMotion.radians(Model.gemCrownAngle)), c6 = cos(Double.pi / 6)
        let tableHeight = Model.gemGirdleHalfHeight + slope * (Model.gemGirdle - Model.gemTable)
        let kiteHeight = tableHeight - slope * (Model.gemKite * c6 - Model.gemTable)
        func point(_ radius: Double, _ degrees: Double, _ z: Double) -> SIMD3<Double> {
            let a = GimbalMotion.radians(degrees)
            return SIMD3(radius * cos(a), radius * sin(a), z)
        }
        // 每一半：台面 6 点、风筝 6 点、腰 12 点
        var points: [SIMD3<Double>] = []
        for side in [1.0, -1] {
            points += (0..<6).map { point(Model.gemTable, Double(60 * $0 + 30), side * tableHeight) }
            points += (0..<6).map { point(Model.gemKite, Double(60 * $0), side * kiteHeight) }
            points += (0..<12).map { point(Model.gemGirdle, Double(30 * $0), side * Model.gemGirdleHalfHeight) }
        }
        var faces: [[Int]] = []
        for half in [0, 24] {
            let table = half, kite = half + 6, girdle = half + 12
            faces.append((0..<6).map { table + $0 })
            for k in 0..<6 {
                faces.append([table + (k + 5) % 6, table + k, kite + k])
                faces.append([table + k, kite + k, girdle + 2 * k + 1, kite + (k + 1) % 6])
                faces.append([kite + k, girdle + 2 * k, girdle + (2 * k + 1) % 12])
                faces.append([kite + k, girdle + (2 * k + 11) % 12, girdle + 2 * k])
            }
        }
        for k in 0..<12 { faces.append([12 + k, 12 + (k + 1) % 12, 36 + (k + 1) % 12, 36 + k]) }

        var mesh = GimbalMesh()
        mesh.addRoundedConvex(points, faces: faces, bevel: Model.gemBevel, scale: Model.gemRadius / Model.gemGirdle)
        return mesh
    }

    /// 凸多面体：每个面向内缩一点，棱和角用过渡法线补上，看起来是圆角
    private mutating func addRoundedConvex(_ points: [SIMD3<Double>], faces: [[Int]], bevel: Double, scale: Double) {
        struct Corner { let position: SIMD3<Double>, normal: SIMD3<Double> }
        var corners: [Int: [Int: Corner]] = [:]   // 面 → 顶点 → 缩进后的角
        var facesAtVertex: [Int: [Int]] = [:]
        var facesAtEdge: [SIMD2<Int>: [Int]] = [:]

        for (f, face) in faces.enumerated() {
            let center = face.map { points[$0] }.reduce(.zero, +) / Double(face.count)
            var normal = normalize(cross(points[face[1]] - points[face[0]], points[face[2]] - points[face[0]]))
            if dot(normal, center) < 0 { normal = -normal }
            for (i, v) in face.enumerated() {
                let p = points[v]
                let a = normalize(points[face[(i + 1) % face.count]] - p), b = normalize(points[face[(i + face.count - 1) % face.count]] - p)
                // 沿角平分线缩进，使新边离原棱正好 bevel
                let bisector = normalize(a + b)
                let position = p + bisector * (bevel / length(cross(a, bisector)))
                corners[f, default: [:]][v] = Corner(position: position * scale, normal: normal)
                facesAtVertex[v, default: []].append(f)
                let next = face[(i + 1) % face.count]
                facesAtEdge[SIMD2(min(v, next), max(v, next)), default: []].append(f)
            }
            polygon(face.compactMap { corners[f]?[$0]?.position }, outward: normal)
        }
        func add(_ patch: [Corner]) {
            let outward = patch.map(\.normal).reduce(.zero, +)
            let facing = cross(patch[1].position - patch[0].position, patch[2].position - patch[0].position)
            let ordered = dot(facing, outward) >= 0 ? patch : patch.reversed()
            let ids = ordered.map { vertex($0.position, $0.normal) }
            for i in 1..<(ids.count - 1) { indices += [ids[0], ids[i], ids[i + 1]] }
        }
        for (edge, pair) in facesAtEdge.sorted(by: { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }) where pair.count == 2 {
            let patch = [corners[pair[0]]?[edge.x], corners[pair[0]]?[edge.y], corners[pair[1]]?[edge.y], corners[pair[1]]?[edge.x]]
            add(patch.compactMap(\.self))
        }
        for (v, around) in facesAtVertex.sorted(by: { $0.key < $1.key }) where around.count > 2 {
            // 绕顶点排好序
            let axis = normalize(points[v])
            let x = normalize(cross(abs(axis.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0), axis)), y = cross(axis, x)
            let patch = around.compactMap { corners[$0]?[v] }.sorted {
                let p = $0.position - points[v] * scale, q = $1.position - points[v] * scale
                return atan2(dot(p, y), dot(p, x)) < atan2(dot(q, y), dot(q, x))
            }
            add(patch)
        }
    }
}

private extension SIMD4<Double> {
    nonisolated var xyz: SIMD3<Double> { SIMD3(x, y, z) }
}
