//
//  HapticService.swift
//  FocusTimer
//
//  触觉反馈服务（iOS 实现；macOS 没有触觉反馈，调用为空操作）
//

import Foundation
#if os(iOS)
import UIKit
#endif

/// 触觉反馈服务
@MainActor
final class HapticService {
    // MARK: - 单例
    static let shared = HapticService()

    #if os(iOS)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let notificationGenerator = UINotificationFeedbackGenerator()
    private let selectionGenerator = UISelectionFeedbackGenerator()
    #endif

    private init() {}

    /// 按引擎给出的提示播放触觉反馈（受「振动反馈」设置控制）
    func play(_ cue: HapticCue) {
        guard AppSettingsManager.shared.vibrationEnabled else { return }
        #if os(iOS)
        switch cue {
        case .started:
            mediumImpact.impactOccurred()
        case .paused, .reset, .presetSelected:
            lightImpact.impactOccurred()
        case .completed:
            notificationGenerator.notificationOccurred(.success)
        case .phaseSwitched:
            selectionGenerator.selectionChanged()
        }
        #endif
    }
}
