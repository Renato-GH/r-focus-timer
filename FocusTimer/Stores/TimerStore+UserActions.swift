//
//  TimerStore+UserActions.swift
//  FocusTimer
//
//  界面上的主操作：计时页主按钮、Mac 菜单栏、键盘快捷键共用
//

import Foundation

extension TimerStore {
    /// 主按钮的文字
    var primaryActionTitle: String {
        switch session {
        case .running: String(localized: "Pause")
        case .paused: String(localized: "Resume")
        case .idle: String(localized: "Start")
        }
    }

    /// 主按钮的图标
    var primaryActionSymbol: String {
        session.isRunning ? "pause.fill" : "play.fill"
    }

    /// 开始 / 暂停 / 继续
    func performPrimaryAction() {
        switch session {
        case .running:
            send(.pause)
        case .paused:
            send(.resume)
        case .idle:
            send(.start)
            requestAlertPermissionIfUndetermined()
        }
    }

    /// 回到前台时：计时已在进行但还没问过通知权限，就补问一次
    ///
    /// 从控制中心、小组件、Siri 开始的计时在后台执行，那时弹不出授权框；
    /// 不在启动时就问，保持「开始计时之后才请求」。
    func requestAlertPermissionIfStarted() {
        guard !session.isIdle else { return }
        requestAlertPermissionIfUndetermined()
    }

    /// 尚未决定时请求通知权限；刚获得授权时，授权状态变化经设置观察重排提醒链
    private func requestAlertPermissionIfUndetermined() {
        #if DEBUG
        // 按脚本检查界面时不弹授权框
        guard !TimerScript.isRequested else { return }
        #endif
        Task {
            await NotificationService.shared.requestAuthorizationIfUndetermined()
        }
    }
}
