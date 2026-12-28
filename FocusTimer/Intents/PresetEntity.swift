//
//  PresetEntity.swift
//  FocusTimer
//
//  计时预设的 AppEntity：供专注模式过滤器选择预设
//

import AppIntents
import Foundation
import SwiftData

struct PresetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timer Preset"
    static let defaultQuery = PresetQuery()

    var id: UUID
    var name: String
    var summary: String
    var config: SessionConfig

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(summary)")
    }

    init(preset: TimerPreset) {
        id = preset.id
        name = preset.displayName
        summary = preset.detailedDescription
        config = preset.sessionConfig
    }
}

struct PresetQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [PresetEntity] {
        try visiblePresets().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [PresetEntity] {
        try visiblePresets()
    }

    /// 按列表顺序排好的未隐藏预设
    @MainActor
    private func visiblePresets() throws -> [PresetEntity] {
        try Persistence.shared.container.mainContext.fetch(TimerPreset.visibleDescriptor).map(PresetEntity.init)
    }
}
