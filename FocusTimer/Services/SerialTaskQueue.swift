//
//  SerialTaskQueue.swift
//  FocusTimer
//
//  主线程上的串行异步队列：新操作等上一个操作完成后才开始
//
//  提醒（AlertCenter）与实时活动（LiveActivityService）的增删都是「先删后加」的多步 async 操作，
//  并发执行会交错，所以各自持有一条队列依次执行。
//

import Foundation

@MainActor
final class SerialTaskQueue {
    private var tail: Task<Void, Never>?

    func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = tail
        tail = Task {
            await previous?.value
            await operation()
        }
    }
}
