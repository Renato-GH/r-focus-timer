//
//  FocusTimerWidgetsBundle.swift
//  FocusTimerWidgets
//
//  扩展入口：小组件、实时活动（自有 + AlarmKit）、控制中心控件
//

import WidgetKit
import SwiftUI

@main
struct FocusTimerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TimerWidget()
        FocusTimerLiveActivity()
        AlarmLiveActivity()
        TimerControl()
    }
}
