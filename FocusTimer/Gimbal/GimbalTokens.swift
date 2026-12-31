//
//  GimbalTokens.swift
//  FocusTimer
//
//  三环万向架的设计常量：动作时长、模型尺寸、镜头、布光。颜色在 Assets.xcassets/Gimbal
//

import Foundation

extension DesignTokens {
    /// 三环万向架
    nonisolated enum Gimbal {
        /// 动作：角度为度，时间为秒
        nonisolated enum Motion {
            /// 四个周期都能整除 60 秒，所以每到整分都回到图标姿态
            static let outerPeriod = 15.0
            static let middlePeriod = 20.0
            static let innerPeriod = 12.0
            static let gemPeriod = 60.0
            /// 图标姿态：中环相对外环、内环相对中环张开的角度
            static let middleAngle = 50.0
            static let innerAngle = 48.0
            /// 图标姿态：外环法线偏离视线的角度、偏向画面哪边
            static let tilt = 36.0
            static let azimuth = 111.0
            /// 外环晃动半角
            static let wobble = 3.0
            /// 视线俯角
            static let viewElevation = 26.0
            /// 启动展开总长，以及外、中、内环各自的起止
            static let unfold = 2.5
            static let unfoldOuter = (start: 0.0, duration: 1.5)
            static let unfoldMiddle = (start: 0.4, duration: 1.7)
            static let unfoldInner = (start: 0.9, duration: 1.6)
            /// 开始时加速、到点前减速
            static let ramp = 3.0
            /// 暂停时滑行到停、继续时重新跟上
            static let coast = 0.8
            /// 紫珠走一格、绿珠走一格
            static let secondStep = 0.25
            static let minuteStep = 0.45
            /// 绿珠走到这个比例时，下一根齿亮起
            static let lightAtFraction = 0.6
            /// 齿变色
            static let toothFade = 0.30
            /// 预告色从 12 点向两边铺开
            static let reveal = 0.6
            /// 启动展开结束前多久开始铺预告色
            static let revealLead = 0.4
            /// 到点后先走完最后一格，满这个时长再滚回
            static let arriveHold = 1.0
            /// 绿珠滚回：系数 × √格数
            static let roll = (factor: 0.45, min: 0.8, max: 2.5)
            /// 环回位（重置、跳过）：系数 × √度数
            static let settle = (factor: 0.18, min: 0.8, max: 2.4)
        }

        /// 模型尺寸（无单位，外齿尖到中心 4.13）
        nonisolated enum Model {
            /// 一圈双轨：内、外轨的中心半径，轨道半宽，厚度，支架数和支架宽
            struct Ring: Sendable {
                let inner: Double, outer: Double
                let halfWidth: Double, thickness: Double
                let hoops: Int, hoopWidth: Double
                /// 珠子的中心半径
                var trackRadius: Double { (inner + outer) / 2 }
                /// 珠子半径：刚好嵌在支架里
                var ballRadius: Double { (outer - inner) / 2 - halfWidth + 0.012 }
            }
            static let outer = Ring(inner: 2.412, outer: 3.19, halfWidth: 0.075, thickness: 0.25, hoops: 12, hoopWidth: 0.095)
            static let middle = Ring(inner: 1.633, outer: 2.17, halfWidth: 0.067, thickness: 0.23, hoops: 4, hoopWidth: 0.105)
            static let inner = Ring(inner: 0.918, outer: 1.418, halfWidth: 0.048, thickness: 0.16, hoops: 12, hoopWidth: 0.05)
            static let bandChamfer = 0.03
            static let hoopHalfThickness = 0.033
            static let hoopChamfer = 0.01

            /// 轴销和轴座；k 是三处的缩放
            static let pinRadius = 0.108
            static let pinInset = 0.02
            static let bossRadius = 0.205
            static let bossBore = 0.02
            static let bossChamfer = 0.022
            static let bossInnerOverhang = 0.012
            static let bossOuterOverhang = 0.014
            /// 朝珠子那面的轴座削薄，否则珠子经过时会嵌进去
            static let bossTrim = 0.034
            static let axleScale = (outer: 1.0, middle: 0.86, gem: 0.66)

            /// 剑形齿
            struct Tooth: Sendable {
                let root: Double, tip: Double
                let width: Double, thickness: Double, rim: Double
            }
            static let toothCount = 60
            static let longToothEvery = 5
            static let longTooth = Tooth(root: 3.20, tip: 4.13, width: 0.375, thickness: 0.24, rim: 0.030)
            static let shortTooth = Tooth(root: 3.23, tip: 3.84, width: 0.295, thickness: 0.17, rim: 0.024)
            /// 肩部（最宽处）在齿长的位置、根部宽度占比
            static let toothShoulder = 0.36
            static let toothRootWidth = 0.30

            /// 黑曜石：明亮式切面，尺寸以腰部半径 1.13 为准，再整体缩放
            static let gemRadius = 0.78
            static let gemGirdle = 1.13
            static let gemKite = 0.86
            static let gemTable = 0.516
            static let gemGirdleHalfHeight = 0.12
            static let gemCrownAngle = 51.6
            static let gemBevel = 0.024
            /// 绕自身轴的安装角：图标姿态下台面朝镜头偏左上
            static let gemMountAngle = -19.0

            /// 网格细分
            static let bandSegments = 240
            static let hoopSegments = 40
            static let axleSegments = 40
            static let ballSegments = 64
        }

        /// 显示
        nonisolated enum Display {
            static let framesPerSecond = 30
            /// 计时页：竖屏时边长占可用宽、高的比例，横屏时占可用高的比例（下方还要放数字）
            static let portraitWidthFraction: CGFloat = 0.8
            static let portraitHeightFraction: CGFloat = 0.4
            /// 竖屏时阶段标签、「已暂停」标记、控制按钮、预设和间距占掉的高度；窗口矮时仪器让位，一屏放得下
            #if os(iOS)
            // iPhone 的文字比 Mac 大
            static let portraitReservedHeight: CGFloat = 364
            #else
            static let portraitReservedHeight: CGFloat = 350
            #endif
            static let landscapeHeightFraction: CGFloat = 0.52
            static let minSide: CGFloat = 136
            static let maxSide: CGFloat = 380
            /// 倒计时数字字号相对仪器边长的比例
            static let digitsToSide: CGFloat = 0.2
            /// 仪器加上数字那一行，总高是边长的多少倍
            static let heightToSide: CGFloat = 1.24
            /// 场景加载好后淡入
            static let fadeIn: TimeInterval = 0.3
            /// 调试预览页
            static let previewSide: CGFloat = 480
            static let digits: CGFloat = 56
            static let clockInterval: TimeInterval = 0.25
            static let meterInterval: TimeInterval = 5
        }

        /// 加载时的占位图：颜色乘上这些系数，接近场景里的平均亮度
        nonisolated enum Placeholder {
            static let metal = 0.18
            static let bead = 0.5
            static let toothDark = 0.4
            static let toothLight = 0.4
        }

        /// 镜头
        nonisolated enum Camera {
            static let distance = 12.5
            /// 半视野的正切：整条时间线里最外的齿尖离画面边 2%
            static let halfFieldTangent = 0.3648
            static let near = 1.0
            static let far = 40.0

            /// 色调曲线：暗部压黑让颜色更浓，高光留一点余地
            static let toe: (strength: Float, length: Float) = (0.5, 0.4)
            static let shoulder: (strength: Float, length: Float, angle: Float) = (0.4, 0.3, 0)
        }

        /// 布光：全部画进环境图，运行时没有实时灯。位置在动作坐标里（x 右、y 里、z 上），颜色是线性比例
        nonisolated enum Light {
            /// 椭圆面光源，朝向原点。power 是总功率
            struct Lamp: Sendable {
                let position: SIMD3<Double>
                let size: SIMD2<Double>
                let power: Double
                let tint: SIMD3<Double>
            }
            static let key = Lamp(position: SIMD3(-7, 1, 11), size: SIMD2(2.6, 2.6), power: 1700, tint: SIMD3(1, 0.93, 0.82))
            static let strip = Lamp(position: SIMD3(8, 2, 7), size: SIMD2(1.2, 10), power: 900, tint: SIMD3(0.75, 0.87, 1))
            static let low = Lamp(position: SIMD3(-6, -10, -5), size: SIMD2(10, 3), power: 520, tint: SIMD3(1, 0.9, 0.78))
            static let rim = Lamp(position: SIMD3(3, 11, 5), size: SIMD2(9, 1.2), power: 900, tint: SIMD3(0.7, 0.85, 1))
            static let kick = Lamp(position: SIMD3(-10, -4, 3), size: SIMD2(1, 7), power: 420, tint: SIMD3(1, 0.75, 0.5))
            /// 只照外环的两盏轮廓光；位置按画面的右、上、朝镜头给
            static let outerRim = [
                Lamp(position: GimbalMotion.right * 9 + GimbalMotion.up * 5 + GimbalMotion.view * 3, size: SIMD2(3, 9), power: 1500, tint: SIMD3(0.72, 0.86, 1)),
                Lamp(position: GimbalMotion.right * 8 - GimbalMotion.up * 5 + GimbalMotion.view * 5, size: SIMD2(3, 9), power: 900, tint: SIMD3(0.72, 0.86, 1)),
            ]
            static let lampGain = (dark: 0.84, light: 0.9)
            static let outerRimGain = 0.22
            static let cardGain = 1.6
            static let gemSkyGain = 2.0

            /// 天空：沿画面偏左上方向的明暗渐变
            static let skyLean = SIMD3(-0.35, 0, 0)
            static let skyStops: [(position: Double, level: Double)] = [(0, 0.03), (0.42, 0.10), (0.58, 0.75), (0.72, 1), (0.86, 0.30), (1, 0.12)]
            static let skyGain = (dark: 0.55, light: 1.15)
            static let skyTint = (dark: SIMD3(1, 1, 1.15), light: SIMD3<Double>(1, 1, 1))

            /// 黑曜石专用的反光板：图标姿态下每个朝前的切面各映出一块，明暗交替
            struct Card: Sendable {
                let direction: SIMD3<Double>
                let radiance: Double
                let isWarm: Bool
            }
            static let cardHalfAngle = 17.0
            static let cardTint = (warm: SIMD3(1, 0.93, 0.86), cool: SIMD3(0.72, 0.84, 1))
            static let gemCards: [Card] = [
                Card(direction: SIMD3(0.035, -0.888, 0.458), radiance: 2.081, isWarm: false),
                Card(direction: SIMD3(-0.055, -0.907, -0.417), radiance: 0.057, isWarm: false),
                Card(direction: SIMD3(-0.562, -0.318, 0.763), radiance: 0.546, isWarm: true),
                Card(direction: SIMD3(-0.532, -0.784, -0.319), radiance: 0.106, isWarm: false),
                Card(direction: SIMD3(-0.821, -0.448, 0.355), radiance: 0.177, isWarm: true),
                Card(direction: SIMD3(0.687, -0.618, -0.382), radiance: 0.095, isWarm: false),
                Card(direction: SIMD3(0.092, 0.068, 0.993), radiance: 1.091, isWarm: true),
                Card(direction: SIMD3(0.887, -0.122, 0.446), radiance: 0.625, isWarm: false),
                Card(direction: SIMD3(0.020, -0.552, -0.834), radiance: 0.475, isWarm: false),
                Card(direction: SIMD3(-0.649, 0.227, 0.726), radiance: 0.200, isWarm: true),
                Card(direction: SIMD3(-0.726, 0.054, -0.686), radiance: 0.119, isWarm: false),
                Card(direction: SIMD3(-0.934, 0.300, -0.193), radiance: 0.165, isWarm: true),
                Card(direction: SIMD3(0.409, 0.067, -0.910), radiance: 0.095, isWarm: false),
                Card(direction: SIMD3(-0.224, 0.799, 0.557), radiance: 0.195, isWarm: true),
                Card(direction: SIMD3(0.629, 0.175, -0.757), radiance: 0.950, isWarm: false),
                Card(direction: SIMD3(0.059, 0.830, 0.554), radiance: 1.834, isWarm: true),
                Card(direction: SIMD3(0.837, 0.369, -0.405), radiance: 0.570, isWarm: false),
                Card(direction: SIMD3(0.479, 0.776, 0.411), radiance: 0.152, isWarm: true),
                Card(direction: SIMD3(-0.235, 0.264, -0.936), radiance: 0.475, isWarm: false),
                Card(direction: SIMD3(-0.652, 0.757, 0.051), radiance: 0.193, isWarm: true),
                Card(direction: SIMD3(0.573, 0.806, -0.147), radiance: 1.820, isWarm: false),
                Card(direction: SIMD3(0.371, 0.647, -0.666), radiance: 0.095, isWarm: false),
                Card(direction: SIMD3(0.061, 0.997, 0.035), radiance: 0.180, isWarm: true),
            ]

            /// 环境图的高（宽是两倍）和预滤波后的立方体边长
            static let mapHeight = 512
            static let cubeSize = 256
        }

        /// 材质
        nonisolated enum Material {
            struct Surface: Sendable {
                var metallic: Float = 0
                var roughness: Float
                var specular: Float = 0.5
                var clearcoat: Float = 0
                var clearcoatRoughness: Float = 0.03
            }
            static let gold = Surface(metallic: 1, roughness: 0.16)
            static let steel = Surface(metallic: 1, roughness: 0.07)
            static let outerRing = Surface(metallic: 1, roughness: 0.36)
            static let middleRing = Surface(metallic: 0.85, roughness: 0.2, clearcoat: 1)
            static let toothRim = Surface(metallic: 1, roughness: 0.25)
            static let toothFill = (dark: Surface(roughness: 0.5, specular: 0.15), light: Surface(metallic: 1, roughness: 0.18, clearcoat: 0.6))
            static let emerald = Surface(roughness: 0.03, clearcoat: 1)
            static let pearl = Surface(metallic: 0.2, roughness: 0.14, clearcoat: 1)
            static let amethyst = Surface(roughness: 0.03, clearcoat: 1)
            static let obsidian = Surface(roughness: 0.09, specular: 1, clearcoat: 1)

            /// 齿的自发光强度（亮面、暗面）
            static func glow(_ tooth: GimbalTooth) -> (light: Double, shade: Double) {
                switch tooth {
                case .blank: (0.22, 0.22)
                case .blankDimmed: (0.10, 0.10)
                case .focusPlanned, .restPlanned: (0.16, 0.16)
                case .focusElapsed: (1.05, 0.95)
                case .restElapsed: (1.0, 0.92)
                }
            }
            /// 填充的光漏到包边上：包边自发光 = 包边颜色 × 填充强度 × 这个比例
            static let rimSpill = 0.2
            /// 贴图里存的是除以它之后的值，免得超过 1 被截断
            static let glowRange = 1.05
        }
    }
}
