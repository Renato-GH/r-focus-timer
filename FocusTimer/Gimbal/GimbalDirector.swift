//
//  GimbalDirector.swift
//  FocusTimer
//
//  把 TimerStore 的状态变化交给 GimbalStory，并回答「此刻画什么、还要不要动」。
//  直接观察 TimerStore，不经过视图更新：窗口被挡住、停在别的标签页时也能记下变化的真实时刻，
//  回来时不会补播
//

import Foundation
import Observation
import QuartzCore
import SwiftUI

@Observable
@MainActor
final class GimbalDirector {
    /// 场景已经画出来，可以撤掉占位图
    private(set) var isShowing = false
    /// 状态每变一次加一，视图据此重画
    private(set) var revision = 0

    /// 启动展开每次运行只播一回；换过标签页、重开窗口都直接画当前时刻
    private static var hasUnfolded = false

    @ObservationIgnored private let store: TimerStore
    @ObservationIgnored private var story: GimbalStory
    /// 某天已完成的专注次数
    @ObservationIgnored private var completedFocus: (Date) -> Int = { _ in 0 }
    @ObservationIgnored private var dayObserver: (any NSObjectProtocol)?

    /// 视图每次更新都会新建一个再丢掉，这里不能做查询、登记之类的事
    init(store: TimerStore) {
        self.store = store
        story = GimbalStory(session: store.session, completed: 0, at: Self.wallTime(CACurrentMediaTime()))
    }

    isolated deinit {
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
    }

    /// 视图出现时调用，重复调用只会对齐一次状态
    func start(completedFocus: @escaping (Date) -> Int) {
        self.completedFocus = completedFocus
        guard dayObserver == nil else { return refresh() }
        let current = current
        story = GimbalStory(session: current.session, completed: current.completed, at: Self.wallTime(CACurrentMediaTime()))
        revision += 1
        // 空闲时跨过零点，珍珠归零
        dayObserver = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        follow()
    }

    /// 场景第一次能画出来
    func ready() {
        if !Self.hasUnfolded {
            Self.hasUnfolded = true
            story.unfold(at: Self.wallTime(CACurrentMediaTime()))
        }
        // 可能正处在 SwiftUI 的更新过程中，等它结束再改
        Task { withAnimation(.easeInOut(duration: DesignTokens.Gimbal.Display.fadeIn)) { isShowing = true } }
    }

    func isMoving(at mediaTime: Double) -> Bool { story.isMoving(at: Self.wallTime(mediaTime)) }

    func frame(at mediaTime: Double, reduceMotion: Bool) -> GimbalFrame {
        story.frame(at: Self.wallTime(mediaTime), reduceMotion: reduceMotion)
    }

    /// 占位图照这个画：还没展开过就是展开的第一帧
    var placeholderFrame: GimbalFrame {
        let now = Self.wallTime(CACurrentMediaTime())
        var story = story
        if !Self.hasUnfolded { story.unfold(at: now) }
        return story.frame(at: now)
    }

    /// 从后台回来、画第一张之前调用，免得先闪一下离开前的状态
    func willReturn() { refresh() }

    /// 此刻的状态和已完成的专注次数。App 激活前 TimerStore 还没对账，后台期间到点的阶段在这里先推算出来。
    /// 次数在计时中按这一段开始的那天算，跨过零点也不变；空闲时按今天算
    private var current: (session: ActiveSession, completed: Int) {
        let (session, records) = store.reconciled(), day = session.phaseStart ?? .now
        let pending = records.count { $0.phase == .work && $0.outcome == .completed && Calendar.current.isDate($0.startDate, inSameDayAs: day) }
        return (session, completedFocus(day) + pending)
    }

    private func refresh() {
        let current = current
        story.change(to: current.session, completedToday: current.completed, at: Self.wallTime(CACurrentMediaTime()))
        revision += 1
    }

    /// onChange 在写入前触发，下一轮主线程任务里再读新值并重新登记；那时专注记录也已入库
    private func follow() {
        withObservationTracking {
            _ = store.session
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
                self?.follow()
            }
        }
    }

    /// 绘制用媒体时间，计时用日历时间。每次现算差值：校时、睡眠后都不会错
    private static func wallTime(_ mediaTime: Double) -> Double {
        Date.timeIntervalSinceReferenceDate + (mediaTime - CACurrentMediaTime())
    }
}
