// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import QuartzCore
import SwiftUI

/// Reusable AppKit host view for rendering any `CharacterPack` through `CompanionRenderer`.
/// Used identically by the desktop overlay panel, Dynamic Island home, and Settings preview.
final class CompanionCharacterHostView: NSView {
    private var renderer: CompanionRenderer?
    private var currentPack: CharacterPack
    private var currentSize: CGFloat = 36
    private var currentPaletteID: String?
    private var currentFacing: CompanionFacingDirection = .right
    private var currentPresentationState: CompanionPresentationState = .body
    private var transitionClipIDOverride: String?
    private var transitionFrameIndexOverride: Int?
    private var isReducedMotion: Bool = false

    private var mixer: CompanionPoseMixer
    private var displayLink: CADisplayLink?
    private var lastFrameAt: TimeInterval = CACurrentMediaTime()
    private var wearableCancellable: AnyCancellable?

    /// Optional explicit wearable state (e.g. for simulated Settings preview).
    /// When nil, the host view mirrors `AudioWearableService.shared.renderState`.
    var wearableStateOverride: AudioWearableRenderState? = nil {
        didSet {
            if wearableStateOverride != oldValue {
                applyCurrentWearableState()
            }
        }
    }

    /// Optional vector look override when rendering the built-in Vorssaint vector mascot.
    var vectorLook: NotchMascotLook = .standard {
        didSet {
            if let vector = renderer as? CompanionVectorRenderer {
                vector.updateLook(vectorLook, mood: vectorMood)
            }
        }
    }
    var vectorMood: NotchMascotMood = .idle {
        didSet {
            if let vector = renderer as? CompanionVectorRenderer {
                vector.updateLook(vectorLook, mood: vectorMood)
            }
        }
    }

    var onClipCompleted: ((String) -> Void)? {
        didSet { mixer.onClipCompleted = onClipCompleted }
    }

    override var isFlipped: Bool { false }

    init(pack: CharacterPack, frame: CGRect = .zero) {
        self.currentPack = pack
        self.mixer = CompanionPoseMixer(pack: pack, at: CACurrentMediaTime())
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        rebuildRenderer(for: pack)
        subscribeToWearableService()
    }

    required init?(coder: NSCoder) {
        let fallback = CharacterRegistry.builtInMascotPack()
        self.currentPack = fallback
        self.mixer = CompanionPoseMixer(pack: fallback, at: CACurrentMediaTime())
        super.init(coder: coder)
        wantsLayer = true
        rebuildRenderer(for: fallback)
        subscribeToWearableService()
    }

    private func subscribeToWearableService() {
        wearableCancellable = AudioWearableService.shared.$renderState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.wearableStateOverride == nil else { return }
                self.applyCurrentWearableState()
            }
    }

    private func applyCurrentWearableState() {
        let state = wearableStateOverride ?? AudioWearableService.shared.renderState
        renderer?.setWearableState(state)
        renderFrame(at: CACurrentMediaTime())
    }

    deinit {
        stopLoop()
    }

    func configure(pack: CharacterPack,
                   size: CGFloat,
                   backingScale: CGFloat,
                   paletteID: String? = nil,
                   facing: CompanionFacingDirection = .right,
                   reduceMotion: Bool = false) {
        let packChanged = pack.id != currentPack.id
            || (pack.usesBuiltInVectorRig ?? false) != (currentPack.usesBuiltInVectorRig ?? false)
            || pack.isFrameBased != currentPack.isFrameBased
        currentPack = pack
        currentSize = size
        currentPaletteID = paletteID
        currentFacing = facing
        isReducedMotion = reduceMotion

        if packChanged || renderer == nil {
            mixer.updatePack(pack, at: CACurrentMediaTime())
            rebuildRenderer(for: pack)
        }

        let scale = max(1, backingScale)
        renderer?.configure(pack: pack, size: size, backingScale: scale, paletteID: paletteID)
        layoutRendererLayer()
        renderFrame(at: CACurrentMediaTime())
    }

    func playClip(_ clipID: String, immediate: Bool = false) {
        _ = mixer.play(clipID, at: CACurrentMediaTime(), reducedMotion: isReducedMotion, immediate: immediate)
        renderFrame(at: CACurrentMediaTime())
    }

    func playIntent(_ intent: CompanionIntent, immediate: Bool = false) {
        _ = mixer.playIntent(intent, at: CACurrentMediaTime(), reducedMotion: isReducedMotion, immediate: immediate)
        renderFrame(at: CACurrentMediaTime())
    }

    func setExpression(_ expression: CompanionExpression, normalizedGaze: CGPoint? = nil) {
        mixer.setExpression(expression, gaze: nil)
        if let normalizedGaze {
            mixer.setNormalizedGaze(normalizedGaze)
        }
        renderFrame(at: CACurrentMediaTime())
    }

    func setNormalizedGaze(_ gaze: CGPoint) {
        mixer.setNormalizedGaze(gaze)
        renderFrame(at: CACurrentMediaTime())
    }

    func setPresentationState(_ state: CompanionPresentationState,
                              clipID: String? = nil,
                              frameIndex: Int? = nil) {
        currentPresentationState = state
        transitionClipIDOverride = clipID
        transitionFrameIndexOverride = frameIndex
        mixer.overrideClipID = clipID
        mixer.overrideFrameIndex = frameIndex
        renderFrame(at: CACurrentMediaTime())
    }

    func setFacing(_ facing: CompanionFacingDirection) {
        guard currentFacing != facing else { return }
        currentFacing = facing
        renderFrame(at: CACurrentMediaTime())
    }

    func startLoop() {
        guard displayLink == nil else { return }
        let link = displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stopLoop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    override func layout() {
        super.layout()
        layoutRendererLayer()
    }

    private func rebuildRenderer(for pack: CharacterPack) {
        renderer?.reset()
        renderer?.rootLayer.removeFromSuperlayer()

        let nextRenderer: CompanionRenderer
        if pack.usesBuiltInVectorRig == true {
            let vector = CompanionVectorRenderer()
            vector.updateLook(vectorLook, mood: vectorMood)
            nextRenderer = vector
        } else if pack.isFrameBased {
            nextRenderer = CompanionFrameRenderer()
        } else {
            nextRenderer = CompanionPixelRenderer()
        }
        renderer = nextRenderer
        layer?.addSublayer(nextRenderer.rootLayer)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        nextRenderer.configure(pack: pack, size: currentSize, backingScale: scale, paletteID: currentPaletteID)
        nextRenderer.setWearableState(wearableStateOverride ?? AudioWearableService.shared.renderState)
        layoutRendererLayer()
    }

    private func layoutRendererLayer() {
        guard let rootLayer = renderer?.rootLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    @objc private func handleDisplayLink(_ sender: CADisplayLink) {
        renderFrame(at: CACurrentMediaTime())
    }

    func renderFrame(at now: TimeInterval) {
        lastFrameAt = now
        let sampled = mixer.sample(at: now, reducedMotion: isReducedMotion)
        if let frameRenderer = renderer as? CompanionFrameRenderer {
            let effectiveClipID = transitionClipIDOverride ?? mixer.currentClip.id
            let effectiveFrameIndex = transitionFrameIndexOverride ?? mixer.currentFrameIndex
            frameRenderer.setFrameState(
                presentationState: currentPresentationState,
                clipID: effectiveClipID,
                frameIndex: effectiveFrameIndex
            )
        }
        renderer?.apply(
            pose: sampled.pose,
            expression: sampled.expression,
            facing: currentFacing,
            reducedMotion: isReducedMotion
        )
    }
}

/// SwiftUI wrapper for embedding `CompanionCharacterHostView` in Settings previews or Island views.
struct CompanionCharacterRepresentable: NSViewRepresentable {
    let pack: CharacterPack
    let size: CGFloat
    var paletteID: String? = nil
    var clipID: String = "idle"
    var presentationState: CompanionPresentationState = .body
    var overrideFrameIndex: Int? = nil
    var expression: CompanionExpression = .neutral
    var gaze: CGPoint = .zero
    var facing: CompanionFacingDirection = .right
    var reduceMotion: Bool = false
    var vectorLook: NotchMascotLook = .standard
    var vectorMood: NotchMascotMood = .idle
    var wearableStateOverride: AudioWearableRenderState? = nil
    var animateLoop: Bool = true

    func makeNSView(context: Context) -> CompanionCharacterHostView {
        let view = CompanionCharacterHostView(pack: pack, frame: CGRect(x: 0, y: 0, width: size * 1.6, height: size * 1.6))
        view.vectorLook = vectorLook
        view.vectorMood = vectorMood
        view.wearableStateOverride = wearableStateOverride
        view.configure(pack: pack, size: size, backingScale: 2, paletteID: paletteID, facing: facing, reduceMotion: reduceMotion)
        view.setPresentationState(presentationState, clipID: overrideFrameIndex != nil ? clipID : nil, frameIndex: overrideFrameIndex)
        if animateLoop { view.startLoop() }
        return view
    }

    func updateNSView(_ nsView: CompanionCharacterHostView, context: Context) {
        let scale = nsView.window?.backingScaleFactor ?? 2
        nsView.vectorLook = vectorLook
        nsView.vectorMood = vectorMood
        nsView.wearableStateOverride = wearableStateOverride
        nsView.configure(pack: pack, size: size, backingScale: scale, paletteID: paletteID, facing: facing, reduceMotion: reduceMotion)
        if context.coordinator.lastClipID != clipID {
            context.coordinator.lastClipID = clipID
            nsView.playClip(clipID)
        }
        nsView.setPresentationState(presentationState, clipID: overrideFrameIndex != nil ? clipID : nil, frameIndex: overrideFrameIndex)
        nsView.setExpression(expression, normalizedGaze: gaze)
        nsView.setFacing(facing)
        if animateLoop {
            nsView.startLoop()
        } else {
            nsView.stopLoop()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastClipID: String = "idle"
    }
}
