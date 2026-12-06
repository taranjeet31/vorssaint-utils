// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore

/// Small, transparent, borderless, nonactivating AppKit panel that hosts the
/// desktop companion using `NotchMascotHostView` and `NotchMascotRig`.
final class DesktopCompanionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class DesktopCompanionPanelHost: NSObject {
    let panel: DesktopCompanionPanel
    private let hostView: NotchMascotHostView
    private let effectsLayer = DesktopCompanionEffectsLayer()

    private var currentCenter: CGPoint = .zero
    private var panelExtent: CGFloat = DesktopCompanionSize.medium.panelExtent
    private var characterSize: CGFloat = DesktopCompanionSize.medium.points
    private var backingScale: CGFloat = 2

    private var displayLink: CADisplayLink?
    private var activeSpec: DesktopCompanionMotionSpec?
    private var activeGeneration: UInt64 = 0
    private var motionStartTime: CFTimeInterval = 0
    private var onMotionComplete: ((UInt64, CGPoint) -> Void)?

    override init() {
        let initialExtent = DesktopCompanionSize.medium.panelExtent
        let rect = CGRect(x: 0, y: 0, width: initialExtent, height: initialExtent)
        panel = DesktopCompanionPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hostView = NotchMascotHostView(frame: CGRect(origin: .zero, size: rect.size))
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
        panel.contentView = hostView
        hostView.wantsLayer = true
        hostView.layer?.addSublayer(effectsLayer)
    }

    deinit {
        displayLink?.invalidate()
        displayLink = nil
    }

    var isVisible: Bool { panel.isVisible }

    /// The exact current visible center in AppKit global screen coordinates.
    var currentVisibleCenter: CGPoint? {
        guard panel.isVisible else { return nil }
        let frame = panel.frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func configure(look: NotchMascotLook, mood: NotchMascotMood, characterSize: CGFloat,
                   panelExtent: CGFloat, backingScale: CGFloat, reduceMotion: Bool,
                   idles: Bool, animated: Bool) {
        self.characterSize = characterSize
        self.panelExtent = panelExtent
        self.backingScale = max(1, backingScale)
        hostView.configure(look: look, size: characterSize, mood: mood, idles: idles,
                           reduceMotion: reduceMotion, animated: animated)
        if panel.isVisible {
            applyPanelFrame(center: currentCenter)
        }
    }

    /// Shows the panel settled at `center` with no active movement loop.
    func showSettled(at center: CGPoint, look: NotchMascotLook, mood: NotchMascotMood,
                     characterSize: CGFloat, panelExtent: CGFloat, backingScale: CGFloat,
                     reduceMotion: Bool) {
        stopMotionDriver()
        self.currentCenter = center
        configure(look: look, mood: mood, characterSize: characterSize,
                  panelExtent: panelExtent, backingScale: backingScale,
                  reduceMotion: reduceMotion, idles: true, animated: false)
        applyPanelFrame(center: center)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    /// Runs a bounded movement described by `spec`. Only drives a transient
    /// `CADisplayLink` for the duration of the motion; stops immediately on settle/cancel.
    func startMotion(_ spec: DesktopCompanionMotionSpec, generation: UInt64,
                     look: NotchMascotLook, mood: NotchMascotMood,
                     characterSize: CGFloat, panelExtent: CGFloat, backingScale: CGFloat,
                     reduceMotion: Bool, completion: @escaping (UInt64, CGPoint) -> Void) {
        stopMotionDriver()
        self.currentCenter = spec.startingPosition
        self.activeSpec = spec
        self.activeGeneration = generation
        self.onMotionComplete = completion

        configure(look: look, mood: mood, characterSize: characterSize,
                  panelExtent: panelExtent, backingScale: backingScale,
                  reduceMotion: reduceMotion, idles: false, animated: false)
        applyPanelFrame(center: spec.startingPosition)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        // Play expressive Core Animation layer cues on the shared rig.
        playRigCue(for: spec, reduceMotion: reduceMotion)

        if spec.duration <= 0 || spec.timingCurve == .immediate {
            currentCenter = spec.destination
            applyPanelFrame(center: spec.destination)
            let gen = generation
            let dest = spec.destination
            activeSpec = nil
            onMotionComplete = nil
            hostView.configure(look: look, size: characterSize, mood: mood, idles: true,
                               reduceMotion: reduceMotion, animated: false)
            completion(gen, dest)
            return
        }

        motionStartTime = CACurrentMediaTime()
        let link = hostView.displayLink(target: self, selector: #selector(stepMotion(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func setExplicitInteractionMode(_ enabled: Bool) {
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
        effectsLayer.frame = hostView.bounds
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
            hostView.mascot.play(.glance)
            if !reduceMotion {
                hostView.mascot.attend(to: CGPoint(x: 0.08, y: -0.02), hold: 0.9)
            }
        case .surprisedGlance:
            hostView.mascot.play(.glance)
        case .happyBounce, .gentleDance, .wakeUp:
            hostView.mascot.play(.celebrate)
        case .watchingPose, .listeningPose:
            hostView.mascot.attend(to: CGPoint(x: 0.04, y: 0.02), hold: 1.4)
        case .sleepyStretch, .yawn:
            hostView.mascot.lookAhead()
        case .peek:
            hostView.mascot.play(.glance)
        case .wobble:
            if !reduceMotion {
                let wobble = CAKeyframeAnimation(keyPath: "transform.rotation.z")
                wobble.values = [0, -0.14, 0.14, -0.08, 0.06, 0]
                wobble.keyTimes = [0, 0.2, 0.45, 0.68, 0.85, 1]
                wobble.duration = 0.55
                hostView.mascot.root.add(wobble, forKey: "wobble")
            }
        }
    }

    func hide() {
        stopMotionDriver()
        clearEffects()
        panel.alphaValue = 1.0
        hostView.mascot.reset(to: .idle)
        hostView.configure(look: hostView.mascot.look, size: characterSize, mood: .idle,
                           idles: false, reduceMotion: true, animated: false)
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
            hostView.configure(look: hostView.mascot.look, size: characterSize, mood: hostView.mascot.mood,
                               idles: true, reduceMotion: hostView.mascot.reduceMotion, animated: false)
            callback?(gen, dest)
        }
    }

    private func applyPanelFrame(center: CGPoint) {
        let frame = DesktopCompanionEnvironment.panelFrame(
            center: center, panelExtent: panelExtent, backingScale: backingScale)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        let localCenter = DesktopCompanionEnvironment.screenToPanelLocal(center, panelFrame: frame)
        hostView.place(at: localCenter, visible: nil)
        effectsLayer.frame = hostView.bounds
        effectsLayer.contentsScale = backingScale
    }

    private func playRigCue(for spec: DesktopCompanionMotionSpec, reduceMotion: Bool) {
        guard !reduceMotion else {
            if spec.action == .peek {
                hostView.mascot.play(.glance)
            }
            return
        }
        let dx = spec.destination.x - spec.startingPosition.x
        let dy = spec.destination.y - spec.startingPosition.y
        let gazeX: CGFloat = dx > 4 ? 0.07 : dx < -4 ? -0.07 : 0
        let gazeY: CGFloat = dy < -4 ? 0.04 : dy > 4 ? -0.04 : 0
        if gazeX != 0 || gazeY != 0 {
            hostView.mascot.attend(to: CGPoint(x: gazeX, y: gazeY), hold: max(0.25, spec.duration * 0.7))
        }
        switch spec.action {
        case .hop, .doubleHop:
            hostView.mascot.play(.celebrate)
        case .roll:
            hostView.mascot.play(.celebrate)
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = dx >= 0 ? Double.pi * 2 : -Double.pi * 2
            spin.duration = max(0.35, spec.duration * 0.85)
            spin.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            hostView.mascot.root.add(spin, forKey: "roll")
        case .peek:
            hostView.mascot.play(.glance)
        case .sidestep:
            hostView.mascot.play(.glance)
        case .float, .glide:
            break
        case .returnHome:
            hostView.mascot.lookAhead()
        case .rest:
            break
        }
    }
}
