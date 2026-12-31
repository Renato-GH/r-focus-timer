//
//  DurationEntry.swift
//  FocusTimer
//
//  预设时长的输入：一个阶段分成「分」「秒」两个数字框，输入先放在文字里，采用时才校正成有效值
//

import Foundation

/// 一个数字框
nonisolated struct DurationEntry: Equatable, Sendable {
    private(set) var range: ClosedRange<Int>
    /// 显示时补零到几位（秒是两位）
    let width: Int
    /// 已采用的值
    private(set) var value: Int
    /// 输入框里的文字
    var text: String

    init(_ value: Int, in range: ClosedRange<Int>, width: Int = 1) {
        self.range = range
        self.width = width
        self.value = min(max(value, range.lowerBound), range.upperBound)
        text = ""
        text = committedText
    }

    /// 已采用的值写成文字
    var committedText: String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }

    /// 只留数字；全角数字换成半角
    static func digits(in text: String) -> String {
        text.compactMap { character -> String? in
            guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
                  scalar.properties.numericType == .decimal, let digit = character.wholeNumberValue else { return nil }
            return String(digit)
        }.joined()
    }

    /// 输入中去掉不是数字的字符
    mutating func keepDigits() {
        let digits = Self.digits(in: text)
        if digits != text { text = digits }
    }

    /// 采用输入的值：超出范围取最近的有效值，空着就恢复原值
    mutating func commit() {
        let digits = Self.digits(in: text)
        if !digits.isEmpty {
            // 位数多到 Int 都放不下，也算超出上限
            value = min(max(Int(digits) ?? range.upperBound, range.lowerBound), range.upperBound)
        }
        text = committedText
    }

    /// 换一个有效范围：值超出就取最近的，正在输入的文字不动
    mutating func limit(to newRange: ClosedRange<Int>) {
        let isTyping = text != committedText
        range = newRange
        value = min(max(value, range.lowerBound), range.upperBound)
        if !isTyping { text = committedText }
    }

    /// 先采用输入的值，再加一或减一；到头后从另一头接着走
    mutating func step(_ delta: Int) {
        commit()
        let count = range.count
        value = range.lowerBound + ((value - range.lowerBound + delta) % count + count) % count
        text = committedText
    }
}

/// 一个阶段的时长：分和秒互不影响，只是总共至少 1 秒
nonisolated struct PhaseDuration: Equatable, Sendable {
    /// 专注最长 120 分 59 秒，休息最长 60 分 59 秒
    static let maxFocusMinutes = 120
    static let maxRestMinutes = 60

    var minutes: DurationEntry {
        didSet { if minutes.value != oldValue.value { limitSeconds() } }
    }
    var seconds: DurationEntry {
        didSet { if seconds != oldValue { filledIn = false } }
    }
    /// 秒的 01 是因为分到了 0 才补上的，用户没碰过
    private var filledIn = false

    init(_ phase: Phase, seconds total: Int) {
        minutes = DurationEntry(total / 60, in: 0...(phase == .work ? Self.maxFocusMinutes : Self.maxRestMinutes))
        seconds = DurationEntry(total % 60, in: 0...59, width: 2)
        limitSeconds()
    }

    /// 分是 0 时秒至少是 1；分离开 0 以后，刚才补上的 01 还原成 00
    private mutating func limitSeconds() {
        let wasZero = seconds.value == 0, restores = filledIn && minutes.value > 0
        var entry = seconds
        entry.limit(to: minutes.value == 0 ? 1...59 : 0...59)
        if restores { entry = DurationEntry(0, in: entry.range, width: entry.width) }
        seconds = entry
        filledIn = wasZero && minutes.value == 0
    }

    /// 已采用的总秒数
    var total: Int { minutes.value * 60 + seconds.value }

    mutating func commit() {
        minutes.commit()
        seconds.commit()
    }
}
