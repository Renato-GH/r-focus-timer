//
//  PresetEditingTests.swift
//  FocusTimerTests
//
//  预设编辑：时长输入的校正和循环、默认名称、排序，以及最长时长能不能正常计时
//

import Foundation
import SwiftData
import Testing
@testable import FocusTimer

struct PresetEditingTests {
    // MARK: - 数字框

    @Test(arguments: [("45", 45), ("0", 1), ("121", 120), ("999999999999999999999999", 120), ("007", 7), ("４５", 45), ("3a0", 30), ("", 25), ("abc", 25)])
    func typedMinutesAreCorrected(text: String, expected: Int) {
        var entry = DurationEntry(25, in: 1...120)
        entry.text = text
        entry.commit()
        #expect(entry.value == expected)
        #expect(entry.text == String(expected))
    }

    @Test func secondsKeepTwoDigits() {
        var entry = DurationEntry(0, in: 0...59, width: 2)
        #expect(entry.text == "00")
        entry.text = "5"
        // 输入中不改动，采用时才补零
        entry.keepDigits()
        #expect(entry.text == "5" && entry.value == 0)
        entry.commit()
        #expect(entry.text == "05" && entry.value == 5)
        entry.text = "60"
        entry.commit()
        #expect(entry.text == "59")
    }

    @Test func onlyDigitsStayInTheField() {
        #expect(DurationEntry.digits(in: "1分2５ -³一①") == "125")
    }

    @Test(arguments: [(1...120, 1), (1...60, 1), (0...59, 2)])
    func steppingWrapsAround(range: ClosedRange<Int>, width: Int) {
        var entry = DurationEntry(range.upperBound, in: range, width: width)
        entry.step(1)
        #expect(entry.value == range.lowerBound)
        entry.step(-1)
        #expect(entry.value == range.upperBound)
        // 一直按下去，每个值都经过一次
        var seen: Set<Int> = []
        for _ in range {
            entry.step(1)
            seen.insert(entry.value)
        }
        #expect(seen == Set(range))
    }

    @Test func steppingUsesWhatWasTyped() {
        var entry = DurationEntry(25, in: 1...120)
        entry.text = "40"
        entry.step(1)
        #expect(entry.value == 41 && entry.text == "41")
    }

    // MARK: - 一个阶段的时长

    @Test func minutesAndSecondsAreIndependent() {
        var focus = PhaseDuration(.work, seconds: 7200)
        #expect(focus.total == 7200)
        focus.seconds.step(-1)
        #expect(focus.minutes.value == 120 && focus.total == 7259)
        focus.minutes.step(1)
        #expect(focus.total == 119)
        #expect(PhaseDuration(.rest, seconds: 3659).total == 3659)
        #expect(PhaseDuration(.rest, seconds: 3660).total == 3600)
    }

    @Test func savingAdoptsBothFields() {
        var rest = PhaseDuration(.rest, seconds: 300)
        rest.minutes.text = "8"
        rest.seconds.text = "30"
        #expect(rest.total == 300)
        rest.commit()
        #expect(rest.total == 510)
    }

    // MARK: - 最长时长

    /// 120 分 59 秒 + 60 分 59 秒：引擎、展示时间线和提醒都按秒走，不会截断
    @Test func longestPresetRunsToTheSecond() throws {
        let start = Date(timeIntervalSince1970: 1_790_589_600)
        let config = SessionConfig(presetID: UUID(), presetName: "长", workSeconds: 7259, restSeconds: 3659)
        let settings = EngineSettings(autoLoop: true)
        let (running, effects) = FocusTimerEngine.reduce(.idle(phase: .work, config: config), .start, now: start, settings: settings)
        #expect(running.endDate == start.addingTimeInterval(7259))
        let alerts = effects.compactMap { if case .scheduleAlerts(let specs) = $0 { specs } else { nil } }.flatMap { $0 }
        #expect(alerts.prefix(2).map(\.fireDate) == [start.addingTimeInterval(7259), start.addingTimeInterval(7259 + 3659)])

        let timeline = FocusTimerEngine.timeline(from: running, now: start, settings: settings)
        #expect(timeline[0].remainingText(at: start) == "120:59")
        #expect(timeline[1].plannedSeconds == 3659 && timeline[1].validFrom == start.addingTimeInterval(7259))

        let (resting, ended) = FocusTimerEngine.reduce(running, .reconcile, now: start.addingTimeInterval(7259), settings: settings)
        #expect(resting.phase == .rest && resting.isRunning)
        #expect(ended.contains { if case .record(let draft) = $0 { draft.actualSeconds == 7259 && draft.outcome == .completed } else { false } })
    }

    @Test func longestPresetIsShownInFull() {
        let preset = TimerPreset(name: "长", workSeconds: 7259, restSeconds: 3659, order: 100)
        #expect(preset.displayText == "120:59+60:59")
    }
}
