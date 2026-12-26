//
//  SoundService.swift
//  FocusTimer
//
//  音效服务：播放 App 自带的 .caf（阶段结束音与通知共用同一文件）
//

import Foundation
import AVFoundation
import os

/// 音效服务
@MainActor
final class SoundService {
    // MARK: - 单例
    static let shared = SoundService()

    /// 开始 / 暂停 / 跳过时的短提示音
    static let cueFileName = "tick.caf"
    /// 静音文件：预约启动的实时活动必须带提醒声音，用它避免与阶段结束通知重复响
    nonisolated static let silentFileName = "silence.caf"

    private var players: [String: AVAudioPlayer] = [:]
    private static let logger = Logger.focusTimer("Sound")

    // MARK: - 初始化
    private init() {
        configureAudioSession()
    }

    /// 配置音频会话：跟随静音开关，与其他 App 的音频混合
    private func configureAudioSession() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            Self.logger.error("配置音频会话失败: \(error.localizedDescription, privacy: .public)")
        }
        #endif
    }

    // MARK: - 播放方法

    /// 播放阶段结束音（用户在设置里选择的那一个）
    func playCompletionSound() {
        play(AppSettingsManager.shared.soundType.fileName)
    }

    /// 播放开始 / 暂停 / 跳过的短提示音
    func playCueSound() {
        play(Self.cueFileName)
    }

    private func play(_ fileName: String) {
        guard AppSettingsManager.shared.soundEnabled, let player = player(for: fileName) else { return }
        player.currentTime = 0
        player.play()
    }

    /// 按文件名缓存播放器，避免每次播放都重新读文件
    private func player(for fileName: String) -> AVAudioPlayer? {
        if let player = players[fileName] { return player }
        guard let url = Bundle.main.url(forResource: fileName, withExtension: nil) else {
            Self.logger.error("找不到音频文件 \(fileName, privacy: .public)")
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            players[fileName] = player
            return player
        } catch {
            Self.logger.error("加载音频失败 \(fileName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
