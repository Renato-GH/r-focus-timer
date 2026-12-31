//
//  DesignTokens.swift
//  FocusTimer
//
//  尺寸、间距、圆角、透明度、动效时长等设计 token（颜色在 Shared/SharedAssets.xcassets/Colors）
//  App 与小组件扩展共用
//
//  会随 Dynamic Type 缩放的尺寸，在视图里用 @ScaledMetric 包一层这里的基准值。
//

import SwiftUI

enum DesignTokens {
    /// 间距
    nonisolated enum Spacing {
        static let hairline: CGFloat = 2
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 30
        static let xxl: CGFloat = 40
    }

    /// 圆角
    enum Radius {
        static let tiny: CGFloat = 3
        static let small: CGFloat = 6
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
    }

    /// 透明度
    enum Opacity {
        /// 胶囊、次要按钮的底色
        static let faint = 0.1
        /// 圆环轨道、休息背景
        static let track = 0.15
        /// 主按钮光晕
        static let halo = 0.2
        /// 选中阴影
        static let shadow = 0.3
        /// 主按钮阴影
        static let strongShadow = 0.4
        /// 非当月日期
        static let dimmed = 0.5
    }

    /// 线宽
    enum Stroke {
        static let hairline: CGFloat = 1
        static let emphasis: CGFloat = 2
    }

    /// 动效
    enum Motion {
        /// 按压反馈
        static let press: TimeInterval = 0.2
        /// 主按钮光晕在运行 / 暂停之间的缩放时长
        static let halo: TimeInterval = 0.4
        /// 预设选择的弹簧响应时间
        static let spring: TimeInterval = 0.3
        /// 阶段切换时背景过渡
        static let phaseChange: TimeInterval = 0.4
    }

    /// 计时页
    nonisolated enum Timer {
        static let ringLineWidth: CGFloat = 12
        static let ringMinDiameter: CGFloat = 180
        static let ringMaxDiameter: CGFloat = 380
        /// 上下排列：圆环直径占窗口宽度的上限
        static let ringWidthFraction: CGFloat = 0.85
        /// 左右排列：为了让整排预设完整可见，圆环最多缩到能用大小的几成；再窄就让预设左右滑动
        static let ringYieldFraction: CGFloat = 0.75
        /// 左右排列时右侧控制列（按钮 + 预设）的最小宽度
        static let sideColumnMinWidth: CGFloat = 320
        /// 左右排列时圆环最多为整排预设让出的宽度（约 6 个按钮加「循环」），预设更多时左右滑动
        static let sideColumnFullRowLimit: CGFloat = 600
        /// 左右排列时计时界面不到上下排列的这个比例，就改成上下排列
        static let sideBySideMinFraction: CGFloat = 0.8
        /// 计时页最上面和最下面的留白
        static let pageTop: CGFloat = 8
        static let pageBottom: CGFloat = 12
        /// 倒计时数字字号相对圆环直径的比例
        static let digitsToDiameter: CGFloat = 0.2
        /// 倒计时数字在圆环内允许的最小缩放
        static let digitsMinimumScale: CGFloat = 0.5
        /// 运行中圆环的刷新间隔（秒）
        static let ringRefreshInterval: TimeInterval = 1
        /// 不足 1 分钟的阶段，圆环一圈至少分这么多步走完，最快每秒 30 步
        static let ringShortSteps: Double = 240
        static let ringFastestInterval: TimeInterval = 1.0 / 30
        /// 非运行状态下不需要刷新，用一个很长的间隔
        static let idleRefreshInterval: TimeInterval = 3600
    }

    /// 控制按钮
    enum Control {
        static let secondaryDiameter: CGFloat = 56
        static let mainDiameter: CGFloat = 72
        static let mainHaloDiameter: CGFloat = 90
        /// 运行中光晕放大倍数
        static let haloScale: CGFloat = 1.1
        /// 按下时的缩放
        static let pressedScale: CGFloat = 0.95
        /// 播放图标视觉居中的水平偏移
        static let playIconOffset: CGFloat = 2
        static let shadowRadius: CGFloat = 8
        static let shadowY: CGFloat = 4
        /// 控制按钮随 Dynamic Type 放大的上限（再大会横向溢出）
        static let maxDynamicTypeSize: DynamicTypeSize = .xxxLarge
    }

    /// 预设按钮
    enum Preset {
        static let buttonMinWidth: CGFloat = 72
        static let buttonMinHeight: CGFloat = 56
        /// 最左边「循环」按钮的宽度
        static let loopMinWidth: CGFloat = 52
        static let selectedScale: CGFloat = 1.05
        static let shadowRadius: CGFloat = 4
        static let shadowY: CGFloat = 2
        /// 管理预设时，每行编辑、删除按钮可点的边长
        static let rowButtonSize: CGFloat = 36
        /// 编辑预设时，分、秒数字框的宽度
        static let durationFieldWidth: CGFloat = 48
    }

    /// 统计页
    enum Stats {
        static let cardMinHeight: CGFloat = 140
        static let chartHeight: CGFloat = 200
        static let barCornerRadius: CGFloat = 4
        /// 列表行左侧日期 / 月份列宽
        static let rowLabelWidth: CGFloat = 44
        /// 列表行右侧数值列宽
        static let rowValueWidth: CGFloat = 36
        static let calendarCellHeight: CGFloat = 40
        static let legendSwatch: CGFloat = 20
        /// 热力图最浅一档的底色透明度（再按强度线性加深到 1）
        static let heatmapBaseOpacity = 0.2
        /// 近 7 天的天数
        static let recentDayCount = 7
    }

    /// 实时活动、灵动岛、小组件、控制中心（扩展）与 Mac 菜单栏
    enum Glance {
        /// 灵动岛紧凑态右侧倒计时的最大宽度（倒计时文本会按最长值占位，需要限宽）
        static let compactCountdownWidth: CGFloat = 52
        /// 中号小组件的圆环直径
        static let mediumRingDiameter: CGFloat = 110
        /// 小组件、实时活动里的圆形按钮直径
        static let buttonDiameter: CGFloat = 44
        /// 按钮底色透明度
        static let buttonTintOpacity = 0.2
        /// 小组件背景的阶段色透明度
        static let backgroundTintOpacity = 0.12
        /// 实时活动过期（阶段已结束）时文字的透明度
        static let staleOpacity = 0.6
        /// Mac 菜单栏弹出面板宽度
        static let menuBarPanelWidth: CGFloat = 260
    }

    /// Mac 窗口
    enum Window {
        static let defaultWidth: CGFloat = 480
        static let defaultHeight: CGFloat = 720
        static let minWidth: CGFloat = 360
        static let minHeight: CGFloat = 520
        /// 设置窗口首次打开的尺寸（之后可拖动调整，系统会记住）
        static let settingsWidth: CGFloat = 520
        static let settingsHeight: CGFloat = 640
        /// 设置里每行图标占的宽度
        static let settingsIconWidth: CGFloat = 20
        /// 添加 / 编辑预设的弹窗
        static let presetEditorWidth: CGFloat = 420
    }
}

// MARK: - 字体

/// 语义字体
///
/// iOS 用系统文字样式，跟随 Dynamic Type；小号文字用 callout（16pt）而不是 caption / footnote。
/// macOS 的系统文字样式普遍偏小（正文 13pt、caption 10pt），改用固定字号，最小 14pt。
enum AppFont {
    /// 说明、日期、坐标轴等次要文字
    static let detail = make(ios: .callout, macSize: MacSize.detail)
    /// 按钮、卡片、列表行里的名称
    static let label = make(ios: .subheadline, macSize: MacSize.body)
    /// 正文
    static let body = make(ios: .body, macSize: MacSize.body)
    /// 设置页等列表的分组标题
    static let sectionHeader = make(ios: .subheadline.weight(.semibold), macSize: MacSize.body, macWeight: .semibold)
    /// 分区标题（「每日分布」等）
    static let sectionTitle = make(ios: .headline, macSize: MacSize.sectionTitle, macWeight: .semibold)
    /// 翻页标题、激励语
    static let title = make(ios: .title3, macSize: MacSize.title)

    /// macOS 字号
    enum MacSize {
        static let detail: CGFloat = 14
        static let body: CGFloat = 15
        static let sectionTitle: CGFloat = 16
        static let title: CGFloat = 18
    }

    private static func make(ios: Font, macSize: CGFloat, macWeight: Font.Weight = .regular) -> Font {
        #if os(macOS)
        .system(size: macSize, weight: macWeight)
        #else
        ios
        #endif
    }
}

// MARK: - 按压反馈

/// 按下时轻微缩小的按钮样式
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? DesignTokens.Control.pressedScale : 1)
            .animation(.easeInOut(duration: DesignTokens.Motion.press), value: configuration.isPressed)
    }
}

// MARK: - 卡片背景

extension View {
    /// 统计卡片 / 分组的统一背景
    func cardBackground() -> some View {
        background(.cardBackground, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.large))
    }
}
