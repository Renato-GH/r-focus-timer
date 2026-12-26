//
//  SoundTypeTests.swift
//  FocusTimerTests
//
//  提示音：每个可选项都有打包进 App 的音频文件（通知与前台播放共用）
//

import Foundation
import Testing
@testable import FocusTimer

@MainActor
struct SoundTypeTests {
    @Test(arguments: SoundType.allCases)
    func everySoundIsBundled(sound: SoundType) {
        #expect(Bundle.main.url(forResource: sound.fileName, withExtension: nil) != nil)
    }

    @Test func cueSoundIsBundled() {
        #expect(Bundle.main.url(forResource: SoundService.cueFileName, withExtension: nil) != nil)
    }

    @Test func silentAlertSoundIsBundled() {
        #expect(Bundle.main.url(forResource: SoundService.silentFileName, withExtension: nil) != nil)
    }
}
