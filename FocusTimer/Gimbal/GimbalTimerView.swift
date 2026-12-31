//
//  GimbalTimerView.swift
//  FocusTimer
//
//  三环计时界面：仪器在上，倒计时数字在下
//

import SwiftUI
import SwiftData

struct GimbalTimerView: View {
    /// 仪器边长（数字按边长等比缩放）
    let side: CGFloat
    /// 场景加载不了，请改用圆环
    let onFailure: () -> Void

    @State private var director: GimbalDirector
    private let store: TimerStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext

    private typealias Tokens = DesignTokens.Timer

    init(store: TimerStore, side: CGFloat, onFailure: @escaping () -> Void) {
        self.store = store
        self.side = side
        self.onFailure = onFailure
        _director = State(initialValue: GimbalDirector(store: store))
    }

    var body: some View {
        let session = store.session
        VStack(spacing: 0) {
            instrument
                .frame(width: side, height: side)
                .accessibilityHidden(true)

            TimelineView(.periodic(from: .now, by: session.isRunning ? Tokens.ringRefreshInterval : Tokens.idleRefreshInterval)) { context in
                TimerDigits(session: session, date: context.date, fontSize: side * DesignTokens.Gimbal.Display.digitsToSide)
                    // 标记挂在数字下面的空当里，不占高度，暂停时上下都不挪动
                    .overlay(alignment: .bottom) {
                        PausedBadge()
                            .fixedSize()
                            .dynamicTypeSize(...DesignTokens.Control.maxDynamicTypeSize)
                            .opacity(session.isPaused ? 1 : 0)
                            .alignmentGuide(.bottom) { $0[.top] }
                    }
                    .timerAccessibility(session, at: context.date)
            }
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
