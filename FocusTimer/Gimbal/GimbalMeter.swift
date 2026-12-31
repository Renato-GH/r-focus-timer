//
//  GimbalMeter.swift
//  FocusTimer
//
//  调试用计量：实际上屏帧数、掉帧、主线程每帧耗时
//

#if DEBUG
import Foundation
import QuartzCore
import Synchronization

nonisolated final class GimbalMeter: Sendable {
    static let shared = GimbalMeter()

    struct Reading: Sendable {
        var seconds = 0.0
        /// 主线程发起的绘制、真正上屏的帧、间隔超过 1.5 倍目标的次数
        var drawn = 0
        var presented = 0
        var late = 0
        /// 主线程每帧耗时（毫秒）
        var averageEncode = 0.0
        var worstEncode = 0.0
        /// 最长的上屏间隔（毫秒）
        var worstInterval = 0.0

        var framesPerSecond: Double { seconds > 0 ? Double(presented) / seconds : 0 }
    }

    private struct State {
        var reading = Reading()
        var encodeTotal = 0.0
        var lastPresented = 0.0
        var since = CACurrentMediaTime()
    }

    private let state = Mutex(State())

    func track(_ drawable: any CAMetalDrawable, framesPerSecond: Int) {
        state.withLock { $0.reading.drawn += 1 }
        // 模拟器没有上屏回调，性能数据本来也不算数
        #if !targetEnvironment(simulator)
        drawable.addPresentedHandler { drawable in
            // 没有上屏的帧时间是 0
            let time = drawable.presentedTime
            guard time > 0 else { return }
            self.state.withLock {
                $0.reading.presented += 1
                // 停过再开始的那次间隔不算掉帧
                let interval = time - $0.lastPresented
                if $0.lastPresented > 0, interval < 1 {
                    if interval > 1.5 / Double(framesPerSecond) { $0.reading.late += 1 }
                    $0.reading.worstInterval = max($0.reading.worstInterval, interval * 1000)
                }
                $0.lastPresented = time
            }
        }
        #endif
    }

    func encoded(_ seconds: Double) {
        state.withLock {
            $0.encodeTotal += seconds
            $0.reading.worstEncode = max($0.reading.worstEncode, seconds * 1000)
        }
    }

    /// 读出从上次读取到现在的数据并清零
    func read() -> Reading {
        state.withLock {
            let now = CACurrentMediaTime()
            var reading = $0.reading
            reading.seconds = now - $0.since
            reading.averageEncode = reading.drawn > 0 ? $0.encodeTotal * 1000 / Double(reading.drawn) : 0
            $0.reading = Reading()
            $0.encodeTotal = 0
            $0.since = now
            return reading
        }
    }
}
#endif
