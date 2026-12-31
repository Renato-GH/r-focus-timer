//
//  Persistence.swift
//  FocusTimer
//
//  SwiftData 容器：使用单独命名的 store 文件（不用默认的 default.store），创建失败时退回内存存储
//

import Foundation
import SwiftData
import os

@MainActor
final class Persistence {
    #if DEBUG
    /// 按脚本检查界面时不碰磁盘上的数据
    static let shared = Persistence(inMemory: TimerScript.isRequested)
    #else
    static let shared = Persistence()
    #endif

    /// store 文件名
    static let storeFileName = AppIdentity.storeFileName

    let container: ModelContainer
    /// 持久化 store 创建失败、当前使用内存存储时的错误描述
    let fallbackReason: String?

    private static let logger = Logger.focusTimer("Persistence")

    init(inMemory: Bool = false) {
        let schema = Schema(versionedSchema: SchemaV1.self)
        do {
            let configuration: ModelConfiguration
            if inMemory {
                configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            } else {
                let directory = URL.applicationSupportDirectory
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                configuration = ModelConfiguration(
                    schema: schema,
                    url: directory.appending(path: Self.storeFileName),
                    cloudKitDatabase: .none
                )
            }
            container = try ModelContainer(
                for: schema,
                migrationPlan: FocusTimerMigrationPlan.self,
                configurations: [configuration]
            )
            fallbackReason = nil
        } catch {
            Self.logger.error("创建持久化 store 失败，改用内存存储: \(error.localizedDescription, privacy: .public)")
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            // 内存存储不依赖磁盘，失败只可能是 schema 本身有误，属于编程错误
            container = try! ModelContainer(for: schema, configurations: [memory])
            fallbackReason = error.localizedDescription
        }
        seedBuiltInPresetsIfNeeded()
        #if DEBUG
        if inMemory, TimerScript.isRequested { TimerScript.seed(container.mainContext) }
        #endif
    }

    /// 没有任何预设时写入内置预设
    ///
    /// 只看 store 里的预设数：内置预设不能删除，正常使用不会降到 0；不再用 UserDefaults 标记，
    /// 否则 store 文件被删除或重建而标记还在时，会一直没有预设。
    private func seedBuiltInPresetsIfNeeded() {
        let context = container.mainContext
        // 查询失败时不播种，免得重复写入
        guard (try? context.fetchCount(FetchDescriptor<TimerPreset>())) == 0 else { return }
        TimerPreset.builtInPresets().forEach(context.insert)
        context.saveOrLog("写入内置预设")
    }

    /// 排序后第一个未隐藏预设的配置（没有预设时用默认配置）
    func firstPresetConfig() -> SessionConfig {
        PresetService(context: container.mainContext).currentConfig(for: nil)
    }
}

extension ModelContext {
    /// 保存，失败只记日志：调用方没有可做的补救（store 打不开时已有内存回退与提示）
    func saveOrLog(_ action: String) {
        do {
            try save()
        } catch {
            Logger.focusTimer("Persistence").error("\(action, privacy: .public)失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
