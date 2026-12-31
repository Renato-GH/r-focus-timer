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

    @Test(arguments: [("45", 45), ("0", 0), ("121", 120), ("999999999999999999999999", 120), ("007", 7), ("４５", 45), ("3a0", 30), ("", 25), ("abc", 25)])
    func typedMinutesAreCorrected(text: String, expected: Int) {
        var entry = DurationEntry(25, in: 0...120)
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

    @Test(arguments: [(0...120, 1), (0...60, 1), (0...59, 2), (1...59, 2)])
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
        #expect(focus.minutes.value == 0 && focus.total == 59)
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

    // MARK: - 不足 1 分钟

    @Test func shortestDurationIsOneSecond() {
        var rest = PhaseDuration(.rest, seconds: 120)
        rest.minutes.step(-1)
        rest.minutes.step(-1)
        #expect(rest.total == 1 && rest.seconds.text == "01")
        // 分是 0 时，秒在 1 到 59 之间循环
        rest.seconds.step(-1)
        #expect(rest.total == 59)
        rest.seconds.step(1)
        #expect(rest.total == 1)
        rest.seconds.text = "0"
        rest.commit()
        #expect(rest.total == 1 && rest.seconds.text == "01")
    }

    /// 输入 0 分、00 秒；秒已经输入但还没采用时，以输入的为准
    @Test(arguments: [("0", "00", 1), ("0", "4", 4), ("0", "0", 1), ("0", "", 1), ("0", "75", 59), ("2", "0", 120), ("", "30", 1530)])
    func typedShortDurationsAreCorrected(minutes: String, seconds: String, expected: Int) {
        var focus = PhaseDuration(.work, seconds: 1500)
        focus.minutes.text = minutes
        focus.seconds.text = seconds
        focus.commit()
        #expect(focus.total == expected)
        #expect(focus.seconds.text == focus.seconds.committedText)
    }

    /// 分一路按过 0 再回到上限，秒还是 00；用户自己改过的秒不动
    @Test func passingZeroMinutesKeepsTheSeconds() {
        var focus = PhaseDuration(.work, seconds: 60)
        focus.minutes.step(-1)
        #expect(focus.total == 1)
        focus.minutes.step(-1)
        #expect(focus.total == 7200 && focus.seconds.text == "00")
        focus.minutes.step(1)
        focus.seconds.step(1)
        focus.seconds.step(-1)
        focus.minutes.step(1)
        #expect(focus.total == 61)
        #expect(PhaseDuration(.work, seconds: 4).total == 4)
    }

    // MARK: - 名称

    private func customNames(_ context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<TimerPreset>(sortBy: [SortDescriptor(\.order)])).filter { !$0.isBuiltIn }.map(\.name)
    }

    @Test func unusedNameTakesTheSmallestFreeNumber() throws {
        let persistence = Persistence(inMemory: true), context = persistence.container.mainContext
        let service = PresetService(context: context)
        func name(_ number: Int) -> String { String(localized: "Custom \(number)") }
        #expect(service.unusedName() == name(1))
        service.add(name: name(1), workSeconds: 60, restSeconds: 60)
        service.add(name: name(3), workSeconds: 60, restSeconds: 60)
        #expect(service.unusedName() == name(2))
        service.add(name: service.unusedName(), workSeconds: 60, restSeconds: 60)
        #expect(service.unusedName() == name(4))
        // 删掉以后号码可以再用
        let first = try #require(try context.fetch(FetchDescriptor<TimerPreset>()).first { $0.name == name(1) })
        service.delete(first)
        #expect(service.unusedName() == name(1))
    }

    // MARK: - 排序

    @Test func customPresetsMoveAndBuiltInsStayFirst() throws {
        let persistence = Persistence(inMemory: true), context = persistence.container.mainContext
        let service = PresetService(context: context)
        for name in ["A", "B", "C"] { service.add(name: name, workSeconds: 60, restSeconds: 60) }
        let all = try context.fetch(FetchDescriptor<TimerPreset>(sortBy: [SortDescriptor(\.order)]))
        let ids = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0.id) })
        let builtIn = try #require(all.first), a = try #require(ids["A"]), b = try #require(ids["B"]), c = try #require(ids["C"])

        service.moveCustom([c], before: a)
        #expect(try customNames(context) == ["C", "A", "B"])
        service.moveCustom([c], before: nil)
        #expect(try customNames(context) == ["A", "B", "C"])
        service.moveCustom([a], before: c)
        #expect(try customNames(context) == ["B", "A", "C"])
        // 落在内置预设上，或拖的是内置预设：不动
        service.moveCustom([b], before: builtIn.id)
        service.moveCustom([builtIn.id], before: nil)
        #expect(try customNames(context) == ["B", "A", "C"])
        #expect(try context.fetch(FetchDescriptor<TimerPreset>(sortBy: [SortDescriptor(\.order)])).prefix(5).allSatisfy(\.isBuiltIn))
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
