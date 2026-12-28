//
//  Phase+Appearance.swift
//  FocusTimer
//
//  阶段的显示名称、图标与配色（颜色定义在 Shared/SharedAssets.xcassets/Colors，App 与扩展共用）
//

import SwiftUI

nonisolated extension Phase {
    /// 显示名称
    var displayName: String {
        switch self {
        case .work: String(localized: "Focus Time")
        case .rest: String(localized: "Break Time")
        }
    }

    /// 简短名称（灵动岛、锁屏小组件等空间有限的地方）
    var shortName: String {
        switch self {
        case .work: String(localized: "Focus")
        case .rest: String(localized: "Break")
        }
    }

    /// SF Symbols 图标
    var symbolName: String {
        switch self {
        case .work: "brain.head.profile"
        case .rest: "cup.and.saucer.fill"
        }
    }

}

/// 颜色来自资源目录生成的符号，App 里默认隔离在 MainActor
extension Phase {
    /// 主题颜色：工作为番茄红，休息为柔和的薄荷绿
    var themeColor: Color {
        switch self {
        case .work: .workPrimary
        case .rest: .restPrimary
        }
    }

    /// 渐变颜色
    var gradientColors: [Color] {
        switch self {
        case .work: [.workPrimary, .workSecondary]
        case .rest: [.restPrimary, .restSecondary]
        }
    }
}
