//
//  TimerPageLayout.swift
//  FocusTimer
//
//  计时页的排列：竖屏上下排列，横屏 / 宽窗口左右排列，计时界面（圆环或三环）占满其余控件留下的空间
//

import SwiftUI

/// 子视图依次是：阶段标签、计时界面、控制按钮、预设
///
/// 先量出另外三项的实际尺寸，剩下的都给计时界面，所以字号和窗口怎么变都尽量一屏放得下。
struct TimerPageLayout: Layout {
    let face: TimerFace
    /// 可见区域（不含标题栏、标签栏）；放不下时内容比它高，由外层滚动
    let viewport: CGSize

    /// 计时界面以外几项的尺寸
    struct Parts: Equatable {
        var labelHeight: CGFloat
        var controls: CGSize
        /// 宽度是整排预设全部可见时需要的宽度
        var presets: CGSize
    }

    struct Plan: Equatable {
        var sideBySide: Bool
        /// 圆环直径，或三环仪器的边长（数字在仪器下面，另占高度）
        var side: CGFloat
        /// 整页的高度
        var height: CGFloat
        /// 左右排列时右侧一列的宽度，上下排列时预设那排的宽度
        var columnWidth: CGFloat
    }

    private typealias Tokens = DesignTokens.Timer

    // MARK: - 计算

    /// 计时界面各不相同的几个数
    private struct Metrics {
        let limits: ClosedRange<CGFloat>
        /// 高是边长的多少倍
        let heightToSide: CGFloat
        /// 阶段标签和计时界面的间距
        let labelGap: CGFloat
        /// 计时界面（连同标签）和控制按钮的间距
        let controlsGap: CGFloat
        /// 画到边框外面的宽度（圆环的线宽有一半在外面）
        let overhang: CGFloat
        /// 计时界面最上面本来就空着的部分占边长的比例
        let blankAbove: CGFloat
        /// 上下排列时边长占窗口宽度的上限
        let widthFraction: CGFloat
        /// 左右排列时，为了让整排预设完整可见，最多缩到能用大小的几成
        let yieldFraction: CGFloat

        init(_ face: TimerFace) {
            typealias Gimbal = DesignTokens.Gimbal.Display
            switch face {
            case .ring:
                limits = Tokens.ringMinDiameter...Tokens.ringMaxDiameter
                heightToSide = 1
                labelGap = DesignTokens.Spacing.lg
                controlsGap = DesignTokens.Spacing.xl
                overhang = Tokens.ringLineWidth / 2
                blankAbove = 0
                widthFraction = Tokens.ringWidthFraction
                yieldFraction = Tokens.ringYieldFraction
            case .gimbal:
                limits = Gimbal.minSide...Gimbal.maxSide
                heightToSide = Gimbal.heightToSide
                labelGap = 0
                controlsGap = DesignTokens.Spacing.lg
                overhang = 0
                blankAbove = Gimbal.blankAbove
                widthFraction = 1
                yieldFraction = 1
            }
        }

        /// 计时界面连同标签的高度
        func blockHeight(side: CGFloat, label: CGFloat) -> CGFloat { side * heightToSide + labelGap + label + overhang }
    }

    static func plan(face: TimerFace, viewport: CGSize, parts: Parts) -> Plan {
        let metrics = Metrics(face)
        let margin = DesignTokens.Spacing.md
        let width = max(0, viewport.width - margin * 2)
        func largest(height: CGFloat) -> CGFloat {
            (height - metrics.blockHeight(side: 0, label: parts.labelHeight)) / metrics.heightToSide
        }

        // 上下排列
        let below = metrics.controlsGap + parts.controls.height + DesignTokens.Spacing.md + parts.presets.height + Tokens.pageBottom
        let stackedLimit = min(width - metrics.overhang * 2, viewport.width * metrics.widthFraction,
                               largest(height: viewport.height - Tokens.pageTop - below))
        let stacked = min(max(stackedLimit, metrics.limits.lowerBound), metrics.limits.upperBound)
        let stackedPlan = Plan(
            sideBySide: false, side: stacked,
            height: max(viewport.height, Tokens.pageTop + metrics.blockHeight(side: stacked, label: parts.labelHeight) + below),
            columnWidth: min(width, parts.presets.width)
        )
        guard viewport.width > viewport.height else { return stackedPlan }

        // 左右排列：右侧一列至少留出放得下控制按钮的宽度
        let available = width - DesignTokens.Spacing.xxl
        let cap = min(largest(height: viewport.height - margin * 2), metrics.limits.upperBound)
        let row = min(parts.presets.width, Tokens.sideColumnFullRowLimit)
        let beside = min(cap, available - Tokens.sideColumnMinWidth, max(available - row, cap * metrics.yieldFraction, metrics.limits.lowerBound))
        // 又窄又扁的窗口：左右排列反而小得多时还是上下排列
        guard beside >= metrics.limits.lowerBound, beside >= stacked * Tokens.sideBySideMinFraction else { return stackedPlan }
        let column = parts.controls.height + DesignTokens.Spacing.xl + parts.presets.height
        return Plan(
            sideBySide: true, side: beside,
            height: max(viewport.height, column),
            columnWidth: min(available - beside, max(parts.presets.width, Tokens.sideColumnMinWidth))
        )
    }

    // MARK: - Layout

    private func measure(_ subviews: Subviews) -> Parts {
        let row = ProposedViewSize(width: max(0, viewport.width - DesignTokens.Spacing.md * 2), height: nil)
        return Parts(
            labelHeight: subviews[0].sizeThatFits(row).height,
            controls: subviews[2].sizeThatFits(row),
            presets: subviews[3].sizeThatFits(.unspecified)
        )
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: viewport.width, height: Self.plan(face: face, viewport: viewport, parts: measure(subviews)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let parts = measure(subviews), metrics = Metrics(face)
        let plan = Self.plan(face: face, viewport: viewport, parts: parts)
        let block = metrics.blockHeight(side: plan.side, label: parts.labelHeight)

        /// 阶段标签和计时界面，以 x 为中线、从 top 往下排：圆环的标签在上面，三环的在下面
        func placeFace(x: CGFloat, top: CGFloat) {
            let faceSize = CGSize(width: plan.side, height: plan.side * metrics.heightToSide)
            let labelTop = face == .ring ? top : top + faceSize.height + metrics.labelGap
            let faceTop = face == .ring ? top + parts.labelHeight + metrics.labelGap : top
            subviews[0].place(at: CGPoint(x: x, y: labelTop), anchor: .top, proposal: ProposedViewSize(width: viewport.width, height: nil))
            subviews[1].place(at: CGPoint(x: x, y: faceTop), anchor: .top, proposal: ProposedViewSize(faceSize))
        }

        let presetsProposal = ProposedViewSize(width: plan.columnWidth, height: parts.presets.height)
        if plan.sideBySide {
            let gap = DesignTokens.Spacing.xxl
            let left = bounds.midX - (plan.side + gap + plan.columnWidth) / 2
            placeFace(x: left + plan.side / 2, top: bounds.midY - block / 2)
            let columnX = left + plan.side + gap + plan.columnWidth / 2
            let columnTop = bounds.midY - (parts.controls.height + DesignTokens.Spacing.xl + parts.presets.height) / 2
            subviews[2].place(at: CGPoint(x: columnX, y: columnTop), anchor: .top, proposal: .unspecified)
            subviews[3].place(at: CGPoint(x: columnX, y: columnTop + parts.controls.height + DesignTokens.Spacing.xl),
                              anchor: .top, proposal: presetsProposal)
        } else {
            // 多出来的高度平分到最上面和按钮、预设之间；预设固定在最下面
            let used = Tokens.pageTop + block + metrics.controlsGap + parts.controls.height
                + DesignTokens.Spacing.md + parts.presets.height + Tokens.pageBottom
            let top = bounds.minY + Tokens.pageTop + max(0, bounds.height - used - plan.side * metrics.blankAbove) / 2
            placeFace(x: bounds.midX, top: top)
            subviews[2].place(at: CGPoint(x: bounds.midX, y: top + block + metrics.controlsGap), anchor: .top, proposal: .unspecified)
            subviews[3].place(at: CGPoint(x: bounds.midX, y: bounds.maxY - Tokens.pageBottom), anchor: .bottom, proposal: presetsProposal)
        }
    }
}
