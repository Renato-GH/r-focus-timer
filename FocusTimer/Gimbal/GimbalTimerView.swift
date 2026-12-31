//
//  GimbalTimerView.swift
//  FocusTimer
//
//  三环计时界面：仪器在上，倒计时数字在下，再下面一行是阶段名和「已暂停」
//

import SwiftUI
import SwiftData

/// 仪器和倒计时数字：仪器边长等于外面给的宽度，数字按边长等比缩放
struct GimbalTimerView: View {
    /// 场景加载不了，请改用圆环
    let onFailure: () -> Void

    @State private var director: GimbalDirector
    private let store: TimerStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext

    private typealias Tokens = DesignTokens.Timer

    init(store: TimerStore, onFailure: @escaping () -> Void) {
        self.store = store
        self.onFailure = onFailure
        _director = State(initialValue: GimbalDirector(store: store))
    }

    var body: some View {
        let session = store.session
        GeometryReader { proxy in
            let side = proxy.size.width
            VStack(spacing: 0) {
                instrument
                    .frame(width: side, height: side)
                    .accessibilityHidden(true)

                TimelineView(.periodic(from: .now, by: session.isRunning ? Tokens.ringRefreshInterval : Tokens.idleRefreshInterval)) { context in
                    TimerDigits(session: session, date: context.date, fontSize: side * DesignTokens.Gimbal.Display.digitsToSide)
                        .timerAccessibility(session, at: context.date)
                }
            }
            .frame(width: side, height: proxy.size.height, alignment: .top)
        }
        .onAppear {
            director.start { [modelContext] day in RecordService(context: modelContext).completedFocusCount(on: day) }
        }
    }

    private var instrument: some View {
        ZStack {
            if !director.isShowing {
                GimbalPlaceholder(frame: director.placeholderFrame)
                    .transition(.opacity)
            }
            GimbalView(revision: [director.revision, reduceMotion ? 1 : 0],
                       onReady: director.ready, onFailure: onFailure, onReturn: director.willReturn,
                       isMoving: director.isMoving) { [director, reduceMotion] time in
                director.frame(at: time, reduceMotion: reduceMotion)
            }
            .opacity(director.isShowing ? 1 : 0)
        }
    }
}

/// 数字下面那一行：阶段名，暂停时右边多一个「已暂停」，两者一起居中
struct GimbalStatusRow: View {
    let session: ActiveSession

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 标记比文字高：一直按它的高度占位，暂停、继续时上下都不挪动
        ZStack {
            badge.hidden()
            HStack(spacing: DesignTokens.Spacing.xs) {
                Text(session.phase.displayName)
                    .font(AppFont.sectionTitle)
                    .foregroundStyle(session.phase.themeColor)
                    .fixedSize()
                if session.isPaused {
                    badge.transition(.opacity)
                }
            }
        }
        .dynamicTypeSize(...DesignTokens.Control.maxDynamicTypeSize)
        .animation(reduceMotion ? nil : .easeInOut(duration: DesignTokens.Motion.press), value: session.isPaused)
    }

    /// 旁白在读剩余时间时已经带上「已暂停」
    private var badge: some View {
        PausedBadge()
            .fixedSize()
            .accessibilityHidden(true)
    }
}
