//
//  Logging.swift
//  FocusTimer
//
//  App 与扩展共用的日志入口：subsystem 统一为 bundle 前缀，各处只给 category
//

import os

nonisolated extension Logger {
    static func focusTimer(_ category: String) -> Logger {
        Logger(subsystem: "io.github.renato-gh.R-FocusTimer", category: category)
    }
}
