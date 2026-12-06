// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore

/// Small, transparent, borderless, nonactivating AppKit panel that hosts the
/// desktop companion using `CompanionCharacterHostView`.
final class DesktopCompanionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class DesktopCompanionContainerView: NSView {
    var onDragBegan: ((CGPoint) -> Void)?
    var onDragMoved: ((CGPoint) -> Void)?
    var onDragEnded: ((CGPoint) -> Void)?
    var onClicked: (() -> Void)?
    var onPositionChanged: ((CGPoint) -> Void)?
    var isDragEnabled: Bool = false

    private var dragOffsetFromCenter: CGPoint = .zero
    private var mouseDownScreenPoint: CGPoint = .zero
    private var isMouseDown = false
    private var didMoveDuringDrag = false

    override func mouseDown(with event: NSEvent) {
        guard isDragEnabled, let window else {
            super.mouseDown(with: event)
            return
        }
        let screenPoint = NSEvent.mouseLocation
        let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
        dragOffsetFromCenter = CGPoint(x: center.x - screenPoint.x, y: center.y - screenPoint.y)
        mouseDownScreenPoint = screenPoint
        isMouseDown = true
        didMoveDuringDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard isMouseDown, isDragEnabled else { return }
        let screenPoint = NSEvent.mouseLocation
        if !didMoveDuringDrag {
            let dist = hypot(screenPoint.x - mouseDownScreenPoint.x, screenPoint.y - mouseDownScreenPoint.y)
            guard dist >= 3.0 else { return }
            didMoveDuringDrag = true
            let startCenter = CGPoint(
                x: mouseDownScreenPoint.x + dragOffsetFromCenter.x,
                y: mouseDownScreenPoint.y + dragOffsetFromCenter.y
            )
            onDragBegan?(startCenter)
        }
        let nextCenter = CGPoint(
            x: screenPoint.x + dragOffsetFromCenter.x,
            y: screenPoint.y + dragOffsetFromCenter.y
        )
        onDragMoved?(nextCenter)
    }

    override func mouseUp(with event: NSEvent) {
        guard isMouseDown else { return }
        isMouseDown = false
        if !didMoveDuringDrag {
            onClicked?()
            return
        }
        didMoveDuringDrag = false
        let screenPoint = NSEvent.mouseLocation
        let finalCenter = CGPoint(
            x: screenPoint.x + dragOffsetFromCenter.x,
            y: screenPoint.y + dragOffsetFromCenter.y
        )
        onDragEnded?(finalCenter)
    }
}

final class DesktopCompanionPanelHost: NSObject {
    let panel: DesktopCompanionPanel
    private let containerView: DesktopCompanionContainerView
    private let characterView: CompanionCharacterHostView
    private let effectsLayer = DesktopCompanionEffectsLayer()
    private let grappleLineLayer = CAShapeLayer()
    private var grappleWorldAnchor: CGPoint?

    private var currentCenter: CGPoint = .zero
    private var panelExtent: CGFloat = DesktopCompanionSize.medium.panelExtent
    private var characterSize: CGFloat = DesktopCompanionSize.medium.points
    private var backingScale: CGFloat = 2
    private var activePack: CharacterPack

    private var displayLink: CADisplayLink?
    private var activeSpec: DesktopCompanionMotionSpec?
    private var activeGeneration: UInt64 = 0
    private var motionStartTime: CFTimeInterval = 0
    private var onMotionComplete: ((UInt64, CGPoint) -> Void)?

    var onDragBegan: ((CGPoint) -> Void)?
    var onDragMoved: ((CGPoint) -> Void)?
    var onDragEnded: ((CGPoint) -> Void)?
    var onClicked: (() -> Void)?
    var onPositionChanged: ((CGPoint) -> Void)?

    override init() {
        let initialExtent = DesktopCompanionSize.medium.panelExtent
        let rect = CGRect(x: 0, y: 0, width: initialExtent, height: initialExtent)
        let registry = CharacterRegistry.shared
        let initialPack = registry.pack(id: registry.defaultCharacterID) ?? CharacterRegistry.builtInMascotPack()
        self.activePack = initialPack

        panel = DesktopCompanionPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        containerView = DesktopCompanionContainerView(frame: CGRect(origin: .zero, size: rect.size))
        characterView = CompanionCharacterHostView(pack: initialPack, frame: CGRect(origin: .zero, size: rect.size))
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]

        containerView.wantsLayer = true
        characterView.autoresizingMask = [.width, .height]
        containerView.addSubview(characterView)
        containerView.layer?.addSublayer(effectsLayer)
        grappleLineLayer.strokeColor = NSColor(srgbRed: 0.16, green: 0.18, blue: 0.22, alpha: 0.92).cgColor
        grappleLineLayer.lineWidth = 1.5
        grappleLineLayer.lineCap = .square
        grappleLineLayer.isHidden = true
        grappleLineLayer.actions = ["path": NSNull(), "hidden": NSNull(), "frame": NSNull()]
        containerView.layer?.addSublayer(grappleLineLayer)
        panel.contentView = containerView

        containerView.onDragBegan = { [weak self] center in
            self?.onDragBegan?(center)
        }
        containerView.onDragMoved = { [weak self] nextCenter in
            self?.movePanelImmediately(to: nextCenter)
            self?.onDragMoved?(nextCenter)
        }
        containerView.onDragEnded = { [weak self] finalCenter in
            self?.movePanelImmediately(to: finalCenter)
            self?.onDragEnded?(finalCenter)
        }
        containerView.onClicked = { [weak self] in
            self?.onClicked?()
        }
    }

    deinit {
        displayLink?.invalidate()
        displayLink = nil
    }

    var isVisible: Bool { panel.isVisible }

    var currentVisibleCenter: CGPoint? {
        guard panel.isVisible else { return nil }
        let frame = panel.frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func movePanelImmediately(to center: CGPoint) {
        currentCenter = center
        applyPanelFrame(center: center)
    }

    func configure(pack: CharacterPack,
                   paletteID: String?,
                   look: NotchMascotLook,
                   mood: NotchMascotMood,
                   characterSize: CGFloat,
                   panelExtent: CGFloat,
                   backingScale: CGFloat,
                   facing: CompanionFacingDirection = .right,
                   reduceMotion: Bool) {
        self.activePack = pack
        self.characterSize = characterSize
        self.panelExtent = panelExtent
        self.backingScale = max(1, backingScale)
        characterView.vectorLook = look
        characterView.vectorMood = mood
        characterView.configure(
            pack: pack,
            size: characterSize,
            backingScale: self.backingScale,
            paletteID: paletteID,
            facing: facing,
            reduceMotion: reduceMotion
        )
        if panel.isVisible {
            applyPanelFrame(center: currentCenter)
        }
    }

    /// Shows the panel settled at `center` with no active movement loop.
    func showSettled(at center: CGPoint,
                     pack: CharacterPack,
                     paletteID: String?,
                     look: NotchMascotLook,
                     mood: NotchMascotMood,
                     characterSize: CGFloat,
                     panelExtent: CGFloat,
                     backingScale: CGFloat,
                     facing: CompanionFacingDirection,
                     reduceMotion: Bool) {
        stopMotionDriver()
        self.currentCenter = center
        configure(
            pack: pack,
            paletteID: paletteID,
            look: look,
            mood: mood,
            characterSize: characterSize,
            panelExtent: panelExtent,
            backingScale: backingScale,
            facing: facing,
            reduceMotion: reduceMotion
        )
        applyPanelFrame(center: center)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        characterView.startLoop()
    }

    /// Runs a bounded movement described by `spec`. Only drives a transient
    /// `CADisplayLink` for the duration of the motion; stops movement driver on settle/cancel.
    func startMotion(_ spec: DesktopCompanionMotionSpec,
                     generation: UInt64,
                     pack: CharacterPack,
                     paletteID: String?,
                     look: NotchMascotLook,
                     mood: NotchMascotMood,
                     characterSize: CGFloat,
                     panelExtent: CGFloat,
                     backingScale: CGFloat,
                     reduceMotion: Bool,
                     completion: @escaping (UInt64, CGPoint) -> Void) {
        stopMotionDriver()
        self.currentCenter = spec.startingPosition
        self.activeSpec = spec
        self.activeGeneration = generation
        self.onMotionComplete = completion

        let dx = spec.destination.x - spec.startingPosition.x
        let facing: CompanionFacingDirection = dx < -2 ? .left : .right

        configure(
            pack: pack,
            paletteID: paletteID,
            look: look,
            mood: mood,
            characterSize: characterSize,
            panelExtent: panelExtent,
            backingScale: backingScale,
            facing: facing,
            reduceMotion: reduceMotion
        )
        applyPanelFrame(center: spec.startingPosition)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        characterView.startLoop()
        playMovementIntent(for: spec, reduceMotion: reduceMotion)

        if spec.duration <= 0 || spec.timingCurve == .immediate {
            currentCenter = spec.destination
            applyPanelFrame(center: spec.destination)
            let gen = generation
            let dest = spec.destination
            activeSpec = nil
            onMotionComplete = nil
            characterView.playIntent(.settle)
            completion(gen, dest)
            return
        }

        motionStartTime = CACurrentMediaTime()
        let link = containerView.displayLink(target: self, selector: #selector(stepMotion(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func playIntent(_ intent: CompanionIntent, expression: CompanionExpression? = nil, immediate: Bool = false) {
        if let expression {
            characterView.setExpression(expression)
        }
        characterView.playIntent(intent, immediate: immediate)
    }

    func playClip(_ clipID: String, expression: CompanionExpression? = nil, immediate: Bool = false) {
        if let expression {
            characterView.setExpression(expression)
        }
        characterView.playClip(clipID, immediate: immediate)
    }

    func setExpression(_ expression: CompanionExpression, normalizedGaze: CGPoint? = nil) {
        characterView.setExpression(expression, normalizedGaze: normalizedGaze)
    }

    func setNormalizedGaze(_ gaze: CGPoint) {
        characterView.setNormalizedGaze(gaze)
    }

    func setFacing(_ facing: CompanionFacingDirection) {
        characterView.setFacing(facing)
    }

    func setPresentationState(_ state: CompanionPresentationState,
                              clipID: String? = nil,
                              frameIndex: Int? = nil) {
        characterView.setPresentationState(state, clipID: clipID, frameIndex: frameIndex)
    }

    func setGrappleWorldAnchor(_ anchor: CGPoint?) {
        grappleWorldAnchor = anchor
        updateGrappleLine()
    }

    private func updateGrappleLine() {
        guard let anchor = grappleWorldAnchor, panel.isVisible else {
            grappleLineLayer.isHidden = true
            grappleLineLayer.path = nil
            return
        }
        let localStart = DesktopCompanionEnvironment.screenToPanelLocal(currentCenter, panelFrame: panel.frame)
        let localEnd = DesktopCompanionEnvironment.screenToPanelLocal(anchor, panelFrame: panel.frame)
        let handOffset = CGPoint(x: localStart.x, y: localStart.y + characterSize * 0.12)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: handOffset.x.rounded(), y: handOffset.y.rounded()))
        path.addLine(to: CGPoint(x: localEnd.x.rounded(), y: localEnd.y.rounded()))
        grappleLineLayer.frame = containerView.bounds
        grappleLineLayer.path = path
        grappleLineLayer.isHidden = false
    }

    func setExplicitInteractionMode(_ enabled: Bool) {
        containerView.isDragEnabled = enabled
        panel.ignoresMouseEvents = !enabled
    }

    func setTemporaryFade(_ faded: Bool, reduceMotion: Bool) {
        let targetAlpha: CGFloat = faded ? 0.14 : 1.0
        guard panel.alphaValue != targetAlpha else { return }
        if reduceMotion {
            panel.alphaValue = targetAlpha
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = faded ? 0.16 : 0.24
                panel.animator().alphaValue = targetAlpha
            }
        }
    }

    func playEffect(_ kind: DesktopCompanionEffectKind,
                    palette: NotchMascotPalette,
                    reduceMotion: Bool) {
        guard panel.isVisible else { return }
        let localCenter = DesktopCompanionEnvironment.screenToPanelLocal(currentCenter, panelFrame: panel.frame)
        effectsLayer.frame = containerView.bounds
        effectsLayer.contentsScale = backingScale
        effectsLayer.playEffect(kind, around: localCenter, characterSize: characterSize,
                                palette: palette, reduceMotion: reduceMotion)
    }

    func clearEffects() {
        effectsLayer.clearAllEffects()
    }

    func playGesture(_ gesture: DesktopCompanionGesture, reduceMotion: Bool) {
        guard panel.isVisible else { return }
        switch gesture {
        case .curiousTilt, .thinking:
            characterView.playIntent(.lookAround)
            characterView.setExpression(.curious)
        case .surprisedGlance:
            characterView.playIntent(.notice)
            characterView.setExpression(.surprised)
        case .happyBounce, .gentleDance:
            characterView.playIntent(.celebrate)
            characterView.setExpression(.happy)
        case .wakeUp:
            characterView.playIntent(.wake)
            characterView.setExpression(.happy)
        case .watchingPose:
            characterView.playIntent(.watch)
            characterView.setExpression(.curious)
        case .listeningPose:
            characterView.playIntent(.music)
            characterView.setExpression(.happy)
        case .sleepyStretch:
            characterView.playIntent(.stretch)
            characterView.setExpression(.tired)
        case .yawn:
            characterView.playIntent(.yawn)
            characterView.setExpression(.sleepy)
        case .peek:
            characterView.playIntent(.peek)
            characterView.setExpression(.curious)
        case .wobble:
            characterView.playIntent(.hop)
        }
    }

    func hide() {
        stopMotionDriver()
        characterView.stopLoop()
        clearEffects()
        setGrappleWorldAnchor(nil)
        setExplicitInteractionMode(false)
        panel.alphaValue = 1.0
        characterView.playIntent(.idle, immediate: true)
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func destroy() {
        hide()
        panel.close()
    }

    private func stopMotionDriver() {
        displayLink?.invalidate()
        displayLink = nil
        activeSpec = nil
        onMotionComplete = nil
    }

    @objc private func stepMotion(_ link: CADisplayLink) {
        guard let spec = activeSpec else {
            stopMotionDriver()
            return
        }
        let elapsed = CACurrentMediaTime() - motionStartTime
        let progress = spec.duration > 0 ? min(1, max(0, elapsed / spec.duration)) : 1
        let position = spec.position(atProgress: progress)
        currentCenter = position
        applyPanelFrame(center: position)

        if progress >= 1 {
            let gen = activeGeneration
            let dest = spec.destination
            let callback = onMotionComplete
            stopMotionDriver()
            characterView.playIntent(.settle)
            callback?(gen, dest)
        }
    }

    private func applyPanelFrame(center: CGPoint) {
        let frame = DesktopCompanionEnvironment.panelFrame(
            center: center, panelExtent: panelExtent, backingScale: backingScale)
        if panel.frame.size == frame.size {
            if panel.frame.origin != frame.origin {
                panel.setFrameOrigin(frame.origin)
            }
        } else if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
        effectsLayer.frame = containerView.bounds
        effectsLayer.contentsScale = backingScale
        updateGrappleLine()
        onPositionChanged?(center)
    }

    private func playMovementIntent(for spec: DesktopCompanionMotionSpec, reduceMotion: Bool) {
        if reduceMotion {
            characterView.playIntent(.idle, immediate: true)
            return
        }
        switch spec.action {
        case .hop, .doubleHop:
            characterView.playIntent(.hop)
        case .roll:
            characterView.playIntent(.jump)
        case .peek:
            characterView.playIntent(.peek)
        case .sidestep:
            characterView.playIntent(.slide)
        case .float, .glide, .returnHome:
            characterView.playIntent(.walk)
        case .rest:
            characterView.playIntent(.settle)
        }
    }
}
