//
//  RecordService.swift
//  FocusTimer
//
//  专注记录的维护操作，以及当天完成次数（其他读取由统计视图里的 @Query 负责）
//

import Foundation
import SwiftData
import os

@MainActor
struct RecordService {
    let context: ModelContext

    private static let logger = Logger.focusTimer("Record")

    /// 某天已完成的专注次数；和统计页一样按开始时间归到那一天，被跳过的不算
    func completedFocusCount(on day: Date = .now, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return 0 }
        let work = Phase.work.rawValue, completed = RecordOutcome.completed.rawValue
        let today = #Predicate<FocusRecord> {
            $0.phaseRaw == work && $0.outcomeRaw == completed && $0.startDate >= start && $0.startDate < end
        }
        do {
            return try context.fetchCount(FetchDescriptor(predicate: today))
        } catch {
            Self.logger.error("读取当天专注次数失败: \(error.localizedDescription, privacy: .public)")
            return 0
        }
    }

    /// 清除本设备上的全部专注记录（预设和设置不受影响）
    func deleteAll() {
        do {
            try context.delete(model: FocusRecord.self)
            try context.save()
        } catch {
            Self.logger.error("清除专注记录失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
