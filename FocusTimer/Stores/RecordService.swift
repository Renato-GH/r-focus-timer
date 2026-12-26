//
//  RecordService.swift
//  FocusTimer
//
//  专注记录的维护操作（读取由统计视图里的 @Query 负责）
//

import Foundation
import SwiftData
import os

@MainActor
struct RecordService {
    let context: ModelContext

    private static let logger = Logger.focusTimer("Record")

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
