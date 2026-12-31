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

        /// 镜头
        nonisolated enum Camera {
            static let distance = 12.5
            /// 半视野的正切：整条时间线里最外的齿尖离画面边 2%
            static let halfFieldTangent = 0.3648
            static let near = 1.0
            static let far = 40.0
        }
    }
}
