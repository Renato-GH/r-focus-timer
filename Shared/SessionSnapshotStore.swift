//
//  SessionSnapshotStore.swift
//  FocusTimer
//
//  计时快照：ActiveSession（进程被杀后恢复）+ 展示时间线（小组件、控制中心读取）。iOS 存 App Group，macOS 存标准 UserDefaults
//
//  App 与扩展共用；不绑定 actor，扩展的时间线提供者在任意线程新建一个实例读取即可。
//

import Foundation
import os

nonisolated final class SessionSnapshotStore {
    /// App Group，只在 iOS 使用（App 与小组件扩展共享）。Mac 没有扩展，签名不带 App Group
    static let appGroupID = "group.io.github.renato-gh.R-FocusTimer"
    static let sessionKey = "activeSession.v1"
    static let timelineKey = "displayTimeline.v1"
    static let handledAlarmIDsKey = "handledAlarmIDs"
    /// 已处理闹钟 ID 最多保留的条数
    static let handledAlarmIDLimit = 32

    private let defaults: UserDefaults
    private static let logger = Logger.focusTimer("Snapshot")

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// iOS：App Group 快照，suite 不可用时退回标准 UserDefaults；macOS：标准 UserDefaults
    static func live() -> SessionSnapshotStore {
        #if os(macOS)
        SessionSnapshotStore(defaults: .standard)
        #else
        SessionSnapshotStore(defaults: UserDefaults(suiteName: appGroupID) ?? .standard)
        #endif
    }

    // MARK: - 计时会话

    func load() -> ActiveSession? {
        decode(ActiveSession.self, forKey: Self.sessionKey)
    }

    func save(_ session: ActiveSession) {
        encode(session, forKey: Self.sessionKey)
    }

    // MARK: - 展示时间线

    /// 当前 + 自动循环推演出的后续阶段（按 validFrom 升序）
    func loadTimeline() -> [TimerDisplay] {
        decode([TimerDisplay].self, forKey: Self.timelineKey) ?? []
    }

    func saveTimeline(_ timeline: [TimerDisplay]) {
        encode(timeline, forKey: Self.timelineKey)
    }

    /// `now` 时刻应显示的状态；App 从未写过快照时为 nil
    func display(at now: Date) -> TimerDisplay? {
        TimerDisplay.current(in: loadTimeline(), at: now)
    }

    // MARK: - 闹钟按钮幂等

    /// 记录一个已处理的闹钟 ID；已处理过时返回 false（用于闹钟按钮 Intent 的幂等）
    func markAlarmHandled(_ id: String) -> Bool {
        var handled = defaults.stringArray(forKey: Self.handledAlarmIDsKey) ?? []
        guard !handled.contains(id) else { return false }
        handled.append(id)
        defaults.set(Array(handled.suffix(Self.handledAlarmIDLimit)), forKey: Self.handledAlarmIDsKey)
        return true
    }

    // MARK: - 私有

    private func decode<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Self.logger.error("读取快照 \(key, privacy: .public) 失败: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func encode<T: Encodable>(_ value: T, forKey key: String) {
        do {
            defaults.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            Self.logger.error("保存快照 \(key, privacy: .public) 失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
