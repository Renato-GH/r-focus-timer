//
//  AppIdentity.swift
//  FocusTimer
//
//  App 与扩展共用的标识和名称：值来自 Config.xcconfig（可用 Local.xcconfig 覆盖），构建时写进两个 target 的 Info.plist
//
//  扩展里 Bundle.main 是扩展自己，所以主 App 的 bundle ID 要单独写进 Info.plist，不能用 bundleIdentifier。
//

import Foundation

nonisolated enum AppIdentity {
    static let bundleID = value("AppBundleID")
    static let appGroupID = value("AppGroupID")
    static let name = value("CFBundleDisplayName")

    /// SwiftData 数据库文件名（只有主 App 用）
    static var storeFileName: String { value("AppStoreFile") }

    private static func value(_ key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else {
            preconditionFailure("Info.plist 缺少 \(key)，检查 Config.xcconfig")
        }
        return value
    }
}
