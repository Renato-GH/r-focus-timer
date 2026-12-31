//
//  PresetService.swift
//  FocusTimer
//
//  预设的写操作（读取由视图里的 @Query 负责）
//
//  运行中的会话持有 SessionConfig 值拷贝，这里的增删改不会影响它；
//  空闲时选中的预设被编辑 / 删除，由 TimerStore.alignConfigIfIdle 跟上。
//

import Foundation
import SwiftData
import SwiftUI

@MainActor
struct PresetService {
    let context: ModelContext

    /// 自定义预设排序的起始值（内置预设在它前面）
    static let customOrderBase = 100

    /// 去掉首尾空白后的名称；只有空白时返回 nil（界面改用占位的名称）
    static func normalizedName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 不填名称时用的「自定义 N」，N 取没用过的最小数
    func unusedName() -> String {
        let taken = Set((try? context.fetch(FetchDescriptor<TimerPreset>()))?.map(\.displayName) ?? [])
        let candidates = (1...).lazy.map { String(localized: "Custom \($0)") }
        return candidates.first { !taken.contains($0) } ?? ""
    }

    /// 添加自定义预设，排在最后
    func add(name: String, workSeconds: Int, restSeconds: Int) {
        guard let name = Self.normalizedName(name) else { return }
        var descriptor = FetchDescriptor<TimerPreset>(sortBy: [SortDescriptor(\.order, order: .reverse)])
        descriptor.fetchLimit = 1
        let lastOrder = (try? context.fetch(descriptor).first?.order) ?? Self.customOrderBase
        context.insert(TimerPreset(
            name: name,
            workSeconds: workSeconds,
            restSeconds: restSeconds,
            order: max(lastOrder + 1, Self.customOrderBase)
        ))
        context.saveOrLog("添加预设")
    }

    /// 修改预设名称与时长
    func update(_ preset: TimerPreset, name: String, workSeconds: Int, restSeconds: Int) {
        guard let name = Self.normalizedName(name) else { return }
        preset.name = name
        preset.workSeconds = workSeconds
        preset.restSeconds = restSeconds
        context.saveOrLog("更新预设")
        TimerStore.shared.alignConfigIfIdle()
    }

    /// 删除自定义预设（内置预设不可删除）
    func delete(_ preset: TimerPreset) {
        guard !preset.isBuiltIn else { return }
        context.delete(preset)
        context.saveOrLog("删除预设")
        TimerStore.shared.alignConfigIfIdle()
    }

    /// 把几个自定义预设挪到另一个自定义预设前面；target 为 nil 时挪到最后
    func moveCustom(_ ids: [UUID], before target: UUID?) {
        let all = (try? context.fetch(FetchDescriptor<TimerPreset>(sortBy: [SortDescriptor(\.order)]))) ?? []
        var custom = all.filter { !$0.isBuiltIn && !ids.contains($0.id) }
        let moving = ids.compactMap { id in all.first { $0.id == id && !$0.isBuiltIn } }
        var index = custom.count
        if let target {
            // 落点不在自定义预设里就不动
            guard let found = custom.firstIndex(where: { $0.id == target }) else { return }
            index = found
        }
        custom.insert(contentsOf: moving, at: index)
        for (index, preset) in custom.enumerated() {
            preset.order = Self.customOrderBase + index
        }
        context.saveOrLog("调整预设顺序")
    }

    /// 指定预设的最新配置；预设已不存在时用排在第一个的预设
    func currentConfig(for presetID: UUID?) -> SessionConfig {
        if let presetID {
            let descriptor = FetchDescriptor<TimerPreset>(predicate: #Predicate { $0.id == presetID })
            if let preset = try? context.fetch(descriptor).first {
                return preset.sessionConfig
            }
        }
        var first = TimerPreset.visibleDescriptor
        first.fetchLimit = 1
        return (try? context.fetch(first).first)?.sessionConfig ?? .fallback
    }
}
