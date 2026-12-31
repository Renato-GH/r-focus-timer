//
//  TimerScript.swift
//  FocusTimer
//
//  按启动参数自动操作计时器，检查界面用，只在 Debug 构建里有。
//
//  -TimerScript "1:start 6:pause 8:resume 12:reset"   启动后第几秒做什么，动作见 perform
//  -TimerPlan 75/20                                    加一个「专注 75 秒、休息 20 秒」的预设并选中
//  -TimerRounds 2                                      当天已完成 2 次专注
//
//  这时专注记录和预设只放在内存里，不读写磁盘上的数据
//

#if DEBUG
import Foundation
import SwiftData

@MainActor
enum TimerScript {
    static var isRequested: Bool { UserDefaults.standard.string(forKey: "TimerScript") != nil }

    /// 固定 ID：用 -activeSession.v1 直接从计时中启动时，快照里的预设对得上
    private static let presetID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")

    /// 内存数据库建好后写入测试用的预设和记录
    static func seed(_ context: ModelContext) {
        let defaults = UserDefaults.standard
        let plan = defaults.string(forKey: "TimerPlan")?.split(separator: "/").compactMap { Int($0) } ?? []
        if plan.count == 2 {
            let preset = TimerPreset(name: "Test", workSeconds: plan[0], restSeconds: plan[1], order: -1)
            if let id = presetID { preset.id = id }
            context.insert(preset)
        }
        for _ in 0..<defaults.integer(forKey: "TimerRounds") {
            context.insert(FocusRecord(draft: FocusRecordDraft(phase: .work, outcome: .completed, startDate: .now, endDate: .now,
                                                               plannedSeconds: 1500, actualSeconds: 1500, pauseCount: 0, presetName: "Test")))
        }
        context.saveOrLog("写入测试数据")
    }

    static func run(_ store: TimerStore) async {
        guard let script = UserDefaults.standard.string(forKey: "TimerScript") else { return }
        let started = ContinuousClock.now
        for step in script.split(separator: " ") {
            let parts = step.split(separator: ":").map(String.init)
            guard parts.count == 2, let time = Double(parts[0]) else { continue }
            try? await Task.sleep(until: started + .seconds(time))
            guard !Task.isCancelled else { return }
            perform(parts[1], store)
        }
    }

    private static func perform(_ action: String, _ store: TimerStore) {
        let settings = AppSettingsManager.shared
        switch action {
        case "start": store.send(.start)
        case "pause": store.send(.pause)
        case "resume": store.send(.resume)
        case "reset": store.send(.reset)
        case "skip": store.send(.skip)
        case "timer": AppRouter.shared.selectedTab = .timer
        case "statistics": AppRouter.shared.selectedTab = .statistics
        default:
            // preset2：选第 3 个预设
            if action.hasPrefix("preset"), let index = Int(action.dropFirst("preset".count)) {
                let presets = (try? Persistence.shared.container.mainContext.fetch(FetchDescriptor<TimerPreset>(sortBy: [SortDescriptor(\.order)]))) ?? []
                if presets.indices.contains(index) { store.send(.select(presets[index].sessionConfig)) }
            } else if let face = TimerFace(rawValue: action) {
                settings.timerFace = face
            } else if let theme = AppTheme(rawValue: action) {
                settings.theme = theme
            }
        }
    }
}
#endif
