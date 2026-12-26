//
//  SchemaV1.swift
//  FocusTimer
//
//  SwiftData 数据模型 V1（兼容 CloudKit：属性全有默认值、不用 unique、枚举存 raw String）
//

import Foundation
import SwiftData

nonisolated enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [FocusRecord.self, TimerPreset.self]
    }

    /// 一段专注记录
    @Model
    final class FocusRecord {
        var id: UUID = UUID()
        var phaseRaw: String = Phase.work.rawValue
        var outcomeRaw: String = RecordOutcome.completed.rawValue
        var startDate: Date = Date.distantPast
        var endDate: Date = Date.distantPast
        var plannedSeconds: Int = 0
        var actualSeconds: Int = 0
        var pauseCount: Int = 0
        var presetName: String = ""
        var tag: String? = nil

        init(draft: FocusRecordDraft) {
            phaseRaw = draft.phase.rawValue
            outcomeRaw = draft.outcome.rawValue
            startDate = draft.startDate
            endDate = draft.endDate
            plannedSeconds = draft.plannedSeconds
            actualSeconds = draft.actualSeconds
            pauseCount = draft.pauseCount
            presetName = draft.presetName
        }
    }

    /// 计时预设
    @Model
    final class TimerPreset {
        var id: UUID = UUID()
        var name: String = ""
        var workSeconds: Int = 1500
        var restSeconds: Int = 300
        var order: Int = 0
        var isBuiltIn: Bool = false
        /// 内置预设可隐藏，不可删除
        var isHidden: Bool = false

        init(name: String, workSeconds: Int, restSeconds: Int, order: Int, isBuiltIn: Bool = false) {
            self.name = name
            self.workSeconds = workSeconds
            self.restSeconds = restSeconds
            self.order = order
            self.isBuiltIn = isBuiltIn
        }
    }
}

nonisolated enum FocusTimerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

typealias FocusRecord = SchemaV1.FocusRecord
typealias TimerPreset = SchemaV1.TimerPreset
