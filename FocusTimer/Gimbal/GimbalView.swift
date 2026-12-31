//
//  GimbalView.swift
//  FocusTimer
//
//  三环万向架的显示视图。只有「画面还在变」并且「看得见」时才挂 CADisplayLink；
//  其余时候画一张就停，不再占用 CPU 和 GPU
//

import CoreGraphics
import Metal
import QuartzCore
import SwiftUI
import os
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// 在 SwiftUI 里显示仪器；按正方形取景
struct GimbalView {
    var framesPerSecond = DesignTokens.Gimbal.Display.framesPerSecond
    /// 内容变了就换一个值：重新判断要不要动，不用动也重画一张
    var revision: AnyHashable = 0
    /// 场景加载好了，而且看得见，马上要画第一张
    var onReady: (() -> Void)?
    /// 场景加载不了
    var onFailure: (() -> Void)?
    /// iPhone 从后台回来，马上要画第一张
    var onReturn: (() -> Void)?
    /// 看得见或看不见了；旁边跟着走的内容可以一起停
    var onVisibilityChange: ((Bool) -> Void)?
    /// 给定时刻（CACurrentMediaTime 的时间轴）之后画面还会不会变。暂停、等待时是 false
    var isMoving: (Double) -> Bool
    /// 给定时刻的画面
    var frame: (Double) -> GimbalFrame

    @Environment(\.colorScheme) private var colorScheme

    fileprivate func update(_ surface: GimbalSurface) {
        surface.frame = frame
        surface.isMoving = isMoving
        surface.onReady = onReady
        surface.onFailure = onFailure
        surface.onReturn = onReturn
        surface.onVisibilityChange = onVisibilityChange
        surface.framesPerSecond = framesPerSecond
        surface.show(GimbalPalette(colorScheme: colorScheme), revision: revision)
    }
}

// MARK: - 绘制和刷新

@MainActor
final class GimbalSurface: NSObject {
    let layer = CAMetalLayer()
    var frame: ((Double) -> GimbalFrame)?
    var framesPerSecond = DesignTokens.Gimbal.Display.framesPerSecond { didSet { if framesPerSecond != oldValue { applyRate() } } }
    var isMoving: ((Double) -> Bool)?
    var onReady: (() -> Void)?
    var onFailure: (() -> Void)?
    var onReturn: (() -> Void)?
    /// 视图在窗口里、窗口看得见、App 不在后台
    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            // 看不见的时候可能换过画面，回来先补一张
            if isVisible { appear() } else { refreshLink() }
            // 可能正处在 SwiftUI 的更新过程中，等它结束再通知
            Task { [onVisibilityChange, isVisible] in onVisibilityChange?(isVisible) }
        }
    }
    var onVisibilityChange: ((Bool) -> Void)?
    /// 由平台视图提供：Mac 的显示链接要从视图取，才会跟着所在的显示器走
    var makeLink: ((Any, Selector) -> CADisplayLink)?

    private var renderer: GimbalRenderer?
    private var palette: GimbalPalette?
    private var revision: AnyHashable?
    private var link: CADisplayLink?
    private var lastDraw: Double?
    private var lastFrame: GimbalFrame?
    private var isReady = false
    /// 至少成功画过一张
    private var hasDrawn = false
    /// 该画的没画成（暂时拿不到画布），下一次刷新再试
    private var needsRetry = false
    private var loading: Task<Void, Never>?

    override init() {
        super.init()
        layer.device = MTLCreateSystemDefaultDevice()
        layer.pixelFormat = GimbalRenderer.pixelFormat
        layer.colorspace = GimbalRenderer.colorSpace
        layer.isOpaque = false
    }

    func show(_ palette: GimbalPalette, revision: AnyHashable) {
        if palette != self.palette {
            self.palette = palette
            load(palette)
        } else if revision != self.revision {
            refreshLink()
            drawOnce()
        }
        self.revision = revision
    }

    func resize(to size: CGSize, scale: CGFloat) {
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard pixels.width > 0, pixels.height > 0, pixels != layer.drawableSize || scale != layer.contentsScale else { return }
        layer.contentsScale = scale
        layer.drawableSize = pixels
        lastFrame = nil
        drawOnce()
    }

    /// 视图被拆掉时调用
    func tearDown() {
        stop()
        loading?.cancel()
        renderer?.retire()
        renderer = nil
    }

    /// CADisplayLink 会强引用目标，必须主动断开
    private func stop() {
        link?.invalidate()
        link = nil
    }

    private func load(_ palette: GimbalPalette) {
        let teeth = (frame?(CACurrentMediaTime()).teeth) ?? GimbalMotion.teeth(focus: 0, rest: 0).map(GimbalToothBlend.steady)
        loading?.cancel()
        loading = Task { [weak self] in
            do {
                let started = CACurrentMediaTime()
                #if DEBUG
                // -GimbalFails YES：检查加载失败时能不能退回圆环
                if UserDefaults.standard.bool(forKey: "GimbalFails") { throw CocoaError(.featureUnsupported) }
                #endif
                let renderer = try await GimbalRenderer(palette: palette, teeth: teeth)
                Logger.focusTimer("gimbal").info("Gimbal scene ready in \(CACurrentMediaTime() - started, format: .fixed(precision: 2)) s")
                // 加载期间外观可能又变了，只认最后一次
                guard let self, !Task.isCancelled, self.palette == palette else { return }
                self.renderer?.retire()
                self.renderer = renderer
                lastFrame = nil
                appear()
            } catch is CancellationError {
                // 视图没了或外观又变了，不用管
            } catch {
                Logger.focusTimer("gimbal").error("Gimbal scene failed to load: \(error)")
                // 换外观时加载失败，就继续用原来那套
                if let self, renderer == nil { onFailure?() }
            }
        }
    }

    /// 马上画一张，再按需要挂显示链接。不能等链接：App 从后台回来，要到完全激活后链接才开始走，
    /// 那之前露出来的是离开前的画面
    private func appear() {
        guard isVisible, renderer != nil else { return }
        if !isReady {
            isReady = true
            onReady?()
        }
        stop()
        lastDraw = nil
        draw(at: CACurrentMediaTime())
        refreshLink()
    }

    private func refreshLink() {
        guard isVisible, renderer != nil, needsFrames(at: CACurrentMediaTime()) else { return stop() }
        guard link == nil else { return }
        lastDraw = nil
        link = makeLink?(self, #selector(step(_:)))
        applyRate()
        link?.add(to: .main, forMode: .common)
    }

    private func applyRate() {
        let rate = Float(framesPerSecond)
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    @objc private func step(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        draw(at: time)
        // 收完了：最后一张已经画好
        if !needsFrames(at: time) { stop() }
    }

    private func needsFrames(at time: Double) -> Bool { needsRetry || (isMoving?(time) ?? false) }

    private func drawOnce() {
        guard isVisible, link == nil else { return }
        draw(at: CACurrentMediaTime())
        if needsRetry { refreshLink() }
    }

    private func draw(at time: Double) {
        needsRetry = false
        guard let renderer, let frame = frame?(time), layer.drawableSize.width > 0 else { return }
        // 和上一张完全一样就不用画（减弱动态效果时大部分时间如此）
        guard frame != lastFrame else { return }
        guard let drawable = layer.nextDrawable() else { return needsRetry = true }
        #if DEBUG
        let started = CACurrentMediaTime()
        GimbalMeter.shared.track(drawable, framesPerSecond: framesPerSecond)
        #endif
        // present 可以在任意线程调用，类型上没标 Sendable
        nonisolated(unsafe) let target = drawable
        do {
            // 画面全由时刻算出，deltaTime 只是给 RealityKit 内部用
            try renderer.draw(frame, to: drawable.texture, deltaTime: lastDraw.map { time - $0 } ?? 0,
                              onScheduled: { target.present() })
            lastDraw = time
            lastFrame = frame
            hasDrawn = true
        } catch {
            Logger.focusTimer("gimbal").error("Gimbal draw failed: \(error)")
            // 一张都画不出来，和加载失败一样处理。可能正处在 SwiftUI 的更新过程中，等它结束再通知
            if !hasDrawn { Task { [onFailure] in onFailure?() } }
        }
        #if DEBUG
        GimbalMeter.shared.encoded(CACurrentMediaTime() - started)
        #endif
    }
}

// MARK: - 平台视图

#if os(macOS)
extension GimbalView: NSViewRepresentable {
    func makeNSView(context: Context) -> GimbalPlatformView { GimbalPlatformView() }
    func updateNSView(_ view: GimbalPlatformView, context: Context) { update(view.surface) }
    static func dismantleNSView(_ view: GimbalPlatformView, coordinator: ()) { view.surface.tearDown() }
}

final class GimbalPlatformView: NSView {
    fileprivate let surface = GimbalSurface()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        surface.makeLink = { [unowned self] target, selector in displayLink(target: target, selector: selector) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { surface.layer }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        occlusionChanged()
    }

    /// 窗口关闭、最小化、被完全挡住，或 App 被隐藏
    @objc private func occlusionChanged() {
        surface.isVisible = window?.occlusionState.contains(.visible) ?? false
    }

    override func layout() {
        super.layout()
        surface.resize(to: bounds.size, scale: window?.backingScaleFactor ?? 1)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        surface.resize(to: bounds.size, scale: window?.backingScaleFactor ?? 1)
    }
}
#else
extension GimbalView: UIViewRepresentable {
    func makeUIView(context: Context) -> GimbalPlatformView { GimbalPlatformView() }
    func updateUIView(_ view: GimbalPlatformView, context: Context) { update(view.surface) }
    static func dismantleUIView(_ view: GimbalPlatformView, coordinator: ()) { view.surface.tearDown() }
}

final class GimbalPlatformView: UIView {
    fileprivate let surface = GimbalSurface()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(surface.layer)
        surface.makeLink = { target, selector in CADisplayLink(target: target, selector: selector) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sceneChanged), name: UIScene.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneChanged), name: UIScene.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 切到别的标签页时视图会离开窗口
    override func didMoveToWindow() {
        super.didMoveToWindow()
        surface.isVisible = window.map { $0.windowScene?.activationState != .background } ?? false
        setNeedsLayout()
    }

    @objc private func sceneChanged(_ notification: Notification) {
        guard let scene = window?.windowScene, notification.object as? UIScene === scene else { return }
        // 收到「将进入前台」时 activationState 还没更新，所以按通知判断
        let isReturning = notification.name == UIScene.willEnterForegroundNotification
        if isReturning { surface.onReturn?() }
        surface.isVisible = isReturning
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.layer.frame = bounds
        CATransaction.commit()
        surface.resize(to: bounds.size, scale: window?.screen.scale ?? traitCollection.displayScale)
    }
}
#endif
