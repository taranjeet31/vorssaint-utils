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

    func hide() {
        stopMotionDriver()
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
        case .hop:
            hostView.mascot.play(.celebrate)
        case .peek:
            hostView.mascot.play(.glance)
        case .float:
            // Subtle tilt/stretch via rig's existing celebrate/pop or gaze.
            break
        case .returnHome:
            hostView.mascot.lookAhead()
        case .rest:
            break
        }
    }
}
