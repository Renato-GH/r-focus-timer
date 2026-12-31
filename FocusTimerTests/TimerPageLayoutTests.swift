//
//  TimerPageLayoutTests.swift
//  FocusTimerTests
//
//  计时页的排列和计时界面大小
//

import SwiftUI
import Testing
@testable import FocusTimer

struct TimerPageLayoutTests {
    /// 实测的控件尺寸：阶段标签（圆环在上方的胶囊、三环下方的一行）、控制按钮、预设那排
    private func parts(_ face: TimerFace, scale: CGFloat = 1) -> TimerPageLayout.Parts {
        TimerPageLayout.Parts(labelHeight: (face == .ring ? 36 : 26) * scale, controls: CGSize(width: 282 * scale, height: 90 * scale),
                              presets: CGSize(width: 500 * scale, height: 64 * scale))
    }

    private func plan(_ face: TimerFace, _ width: CGFloat, _ height: CGFloat, scale: CGFloat = 1) -> TimerPageLayout.Plan {
        TimerPageLayout.plan(face: face, viewport: CGSize(width: width, height: height), parts: parts(face, scale: scale))
    }

    /// 改版前同样大小的窗口里，计时界面有多大（三环、圆环）
    nonisolated struct Window: CustomTestStringConvertible {
        let name: String
        let width: CGFloat, height: CGFloat
        let gimbalBefore: CGFloat, ringBefore: CGFloat
        var sideBySide = false
        var testDescription: String { name }
    }

    /// 高度不含标题栏、标签栏
    nonisolated static let windows = [
        Window(name: "Mac 最小窗口", width: 360, height: 520, gimbalBefore: 137, ringBefore: 234),
        Window(name: "Mac 360×708", width: 360, height: 656, gimbalBefore: 246, ringBefore: 270),
        Window(name: "Mac 默认窗口", width: 480, height: 720, gimbalBefore: 288, ringBefore: 324),
        Window(name: "Mac 横向窗口", width: 700, height: 520, gimbalBefore: 188, ringBefore: 188, sideBySide: true),
        Window(name: "Mac 大窗口", width: 1200, height: 788, gimbalBefore: 380, ringBefore: 380, sideBySide: true),
        Window(name: "iPhone 12 mini", width: 375, height: 679, gimbalBefore: 254, ringBefore: 281),
        Window(name: "iPhone 12 mini 横屏", width: 712, height: 305, gimbalBefore: 158, ringBefore: 180, sideBySide: true),
    ]

    @Test(arguments: windows, TimerFace.allCases)
    func faceGrowsAndEverythingFits(window: Window, face: TimerFace) {
        let plan = plan(face, window.width, window.height)
        let before = face == .gimbal ? window.gimbalBefore : window.ringBefore
        #expect(plan.side >= before)
        // 一屏放得下，左右也不出边
        #expect(plan.height == window.height)
        #expect(plan.sideBySide == window.sideBySide)
        let columns = plan.sideBySide ? plan.side + DesignTokens.Spacing.xxl + plan.columnWidth : max(plan.side, plan.columnWidth)
        #expect(columns <= window.width - DesignTokens.Spacing.md * 2 + 0.01)
    }

    @Test func gimbalNearlyFillsANarrowWindow() {
        let side = plan(.gimbal, 360, 656).side
        #expect((320...330).contains(side))
    }

    /// 系统字号放到最大、控件变高时先缩小计时界面，仍然一屏放得下
    @Test(arguments: TimerFace.allCases)
    func largerControlsShrinkTheFace(face: TimerFace) {
        let large = plan(face, 375, 679, scale: 1.6)
        #expect(large.side < plan(face, 375, 679).side)
        #expect(large.height == 679)
    }

    /// 再矮就不缩了，改成上下滚动
    @Test(arguments: TimerFace.allCases)
    func tooShortWindowsScroll(face: TimerFace) {
        let tiny = plan(face, 300, 320)
        #expect(tiny.side == (face == .ring ? DesignTokens.Timer.ringMinDiameter : DesignTokens.Gimbal.Display.minSide))
        #expect(tiny.height > 320)
    }

    /// 窗口刚建好时可能先给一个零尺寸：不能算出负数
    @Test(arguments: TimerFace.allCases)
    func emptyViewportStaysValid(face: TimerFace) {
        let empty = plan(face, 0, 0)
        #expect(empty.side > 0 && empty.columnWidth == 0 && empty.height > 0)
    }

    /// 横向窗口：三环优先放大，圆环先让整排预设完整可见，让到四分之三为止
    @Test func ringYieldsToThePresetRow() {
        let wide = plan(.ring, 1000, 560)
        #expect(wide.columnWidth == 500)
        let narrow = plan(.ring, 760, 560), limit = DesignTokens.Timer.ringMaxDiameter * DesignTokens.Timer.ringYieldFraction
        #expect(narrow.columnWidth < 500 && narrow.side >= limit)
        #expect(plan(.gimbal, 760, 560).side > narrow.side)
    }

    /// 拖动窗口边时大小跟着连续变化，只有上下排列换成左右排列那一下例外
    @Test(arguments: TimerFace.allCases)
    func resizingIsContinuous(face: TimerFace) {
        for height in stride(from: CGFloat(520), through: 900, by: 95) {
            var last = plan(face, 360, height)
            for width in 361...1400 {
                let next = plan(face, CGFloat(width), height)
                if next.sideBySide == last.sideBySide {
                    #expect(abs(next.side - last.side) <= 1.01)
                }
                last = next
            }
        }
    }

    #if os(macOS)
    /// 三环数字下面那一行：暂停、继续、换阶段，高度都不变
    @Test func statusRowKeepsItsHeight() {
        let config = SessionConfig.fallback, now = Date.now
        let sessions: [ActiveSession] = [
            .idle(phase: .work, config: config),
            .running(phase: .rest, config: config, phaseStart: now, endDate: now.addingTimeInterval(300), pauseCount: 0, unattendedCycles: 0),
            .paused(phase: .work, config: config, phaseStart: now, remaining: 60, pauseCount: 1, unattendedCycles: 0),
        ]
        let heights = sessions.map { NSHostingController(rootView: GimbalStatusRow(session: $0)).sizeThatFits(in: CGSize(width: 1000, height: 1000)).height }
        #expect(heights[0] > 0)
        #expect(Set(heights).count == 1)
    }
    #endif
}
