//
//  AppRouter.swift
//  FocusTimer
//
//  App 级导航状态：当前标签页（点击通知时切回计时页）
//

import Observation

/// 主界面标签页
enum AppTab: Hashable {
    case timer
    case statistics
    case settings
}

@Observable
@MainActor
final class AppRouter {
    static let shared = AppRouter()

    var selectedTab: AppTab = .timer

    private init() {}
}
