// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import QuartzCore

// MARK: - Expanded Action Library

enum DesktopCompanionLocomotion: String, Equatable, CaseIterable {
    case float
    case hop
    case doubleHop
    case glide
    case roll
    case softLanding
    case sidestep
    case windowEdgeRelocate
    case displayMigrate
    case returnHome
}

enum DesktopCompanionGesture: String, Equatable, CaseIterable {
    case curiousTilt
    case surprisedGlance
    case happyBounce
    case watchingPose
    case listeningPose
    case thinking
    case gentleDance
    case sleepyStretch
    case yawn
    case peek
    case wakeUp
    case wobble
}

enum DesktopCompanionEffectKind: String, Equatable, CaseIterable, Identifiable {
    case musicalNotes
    case playSymbol
    case questionMark
    case exclamationMark
    case stars
    case hearts
    case sleepZ

    var id: String { rawValue }
}

enum DesktopCompanionEffectCleanupPolicy: Equatable {
    case removeOnCompletion
    case removeOnStateChange(maxDuration: TimeInterval)
}

enum DesktopCompanionEffectReduceMotionAlternative: Equatable {
    case staticFade(duration: TimeInterval)
    case briefBadge(duration: TimeInterval)
}

struct DesktopCompanionEffectSpec: Equatable {
    let kind: DesktopCompanionEffectKind
    let duration: TimeInterval
    let visibleBounds: CGRect
    let cleanupPolicy: DesktopCompanionEffectCleanupPolicy
    let reduceMotionAlternative: DesktopCompanionEffectReduceMotionAlternative

    static func spec(for kind: DesktopCompanionEffectKind, characterSize: CGFloat) -> DesktopCompanionEffectSpec {
        let extent = max(14, characterSize * 0.48)
        let bounds = CGRect(x: -extent / 2, y: -extent / 2, width: extent, height: extent)
        switch kind {
        case .musicalNotes:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 1.55, visibleBounds: bounds,
                cleanupPolicy: .removeOnCompletion,
                reduceMotionAlternative: .briefBadge(duration: 1.1)
            )
        case .playSymbol:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 1.4, visibleBounds: bounds,
                cleanupPolicy: .removeOnStateChange(maxDuration: 1.8),
                reduceMotionAlternative: .briefBadge(duration: 1.0)
            )
        case .questionMark:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 1.25, visibleBounds: bounds,
                cleanupPolicy: .removeOnCompletion,
                reduceMotionAlternative: .staticFade(duration: 0.9)
            )
        case .exclamationMark:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 0.95, visibleBounds: bounds,
                cleanupPolicy: .removeOnCompletion,
                reduceMotionAlternative: .staticFade(duration: 0.7)
            )
        case .stars:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 1.35, visibleBounds: bounds,
                cleanupPolicy: .removeOnCompletion,
                reduceMotionAlternative: .staticFade(duration: 0.9)
            )
        case .hearts:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 1.4, visibleBounds: bounds,
                cleanupPolicy: .removeOnCompletion,
                reduceMotionAlternative: .staticFade(duration: 0.95)
            )
        case .sleepZ:
            return DesktopCompanionEffectSpec(
                kind: kind, duration: 1.8, visibleBounds: bounds,
                cleanupPolicy: .removeOnCompletion,
                reduceMotionAlternative: .staticFade(duration: 1.2)
            )
        }
    }
}

// MARK: - Core Animation Accessory Layer Host

/// Lightweight native vector/shape accessory renderer attached inside the
/// companion's existing `panelExtent`. Bounded one-shot animations only.
final class DesktopCompanionEffectsLayer: CALayer {
    private var activeEffectToken: UInt64 = 0

    override init() {
        super.init()
        isGeometryFlipped = true
        actions = [
            "position": NSNull(),
            "bounds": NSNull(),
            "sublayers": NSNull(),
            "opacity": NSNull(),
        ]
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func clearAllEffects() {
        activeEffectToken &+= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sublayers?.forEach {
            $0.removeAllAnimations()
            $0.removeFromSuperlayer()
        }
        CATransaction.commit()
    }

    func playEffect(_ kind: DesktopCompanionEffectKind,
                    around localCenter: CGPoint,
                    characterSize: CGFloat,
                    palette: NotchMascotPalette,
                    reduceMotion: Bool) {
        clearAllEffects()
        activeEffectToken &+= 1
        let token = activeEffectToken
        let spec = DesktopCompanionEffectSpec.spec(for: kind, characterSize: characterSize)

        let shapeLayer = makeVectorLayer(for: kind, size: spec.visibleBounds.width, palette: palette)
        let anchor = CGPoint(
            x: localCenter.x + characterSize * 0.44,
            y: localCenter.y - characterSize * 0.44
        )
        shapeLayer.position = anchor
        shapeLayer.opacity = 0
        addSublayer(shapeLayer)

        if reduceMotion {
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.95, 0.95, 0]
            fade.keyTimes = [0, 0.15, 0.78, 1]
            let dur: TimeInterval
            switch spec.reduceMotionAlternative {
            case .staticFade(let d), .briefBadge(let d): dur = d
            }
            fade.duration = dur
            shapeLayer.add(fade, forKey: "effectFade")
            DispatchQueue.main.asyncAfter(deadline: .now() + dur + 0.05) { [weak self, weak shapeLayer] in
                guard let self, self.activeEffectToken == token else { return }
                shapeLayer?.removeFromSuperlayer()
            }
            return
        }

        let rise = CABasicAnimation(keyPath: "position.y")
        rise.fromValue = anchor.y + 4
        rise.toValue = anchor.y - max(12, characterSize * 0.42)
        rise.duration = spec.duration
        rise.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        sway.values = [-0.14, 0.12, -0.06]
        sway.keyTimes = [0, 0.5, 1]
        sway.duration = spec.duration

        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0, 1, 1, 0]
        opacity.keyTimes = [0, 0.16, 0.72, 1]
        opacity.duration = spec.duration

        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.65, 1.08, 1.0, 0.9]
        scale.keyTimes = [0, 0.2, 0.7, 1]
        scale.duration = spec.duration

        let group = CAAnimationGroup()
        group.animations = [rise, sway, opacity, scale]
        group.duration = spec.duration
        group.isRemovedOnCompletion = true
        shapeLayer.add(group, forKey: "effectOneShot")

        DispatchQueue.main.asyncAfter(deadline: .now() + spec.duration + 0.05) { [weak self, weak shapeLayer] in
            guard let self, self.activeEffectToken == token else { return }
            shapeLayer?.removeFromSuperlayer()
        }
    }

    private func makeVectorLayer(for kind: DesktopCompanionEffectKind,
                                 size: CGFloat,
                                 palette: NotchMascotPalette) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.isGeometryFlipped = true
        layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        layer.contentsScale = contentsScale
        let path = CGMutablePath()

        switch kind {
        case .musicalNotes:
            // Eighth note silhouette.
            let noteHead = CGRect(x: size * 0.18, y: size * 0.58, width: size * 0.34, height: size * 0.26)
            path.addEllipse(in: noteHead)
            path.move(to: CGPoint(x: size * 0.49, y: size * 0.70))
            path.addLine(to: CGPoint(x: size * 0.49, y: size * 0.16))
            path.addLine(to: CGPoint(x: size * 0.80, y: size * 0.26))
            path.addLine(to: CGPoint(x: size * 0.80, y: size * 0.40))
            path.addLine(to: CGPoint(x: size * 0.55, y: size * 0.32))
            path.addLine(to: CGPoint(x: size * 0.55, y: size * 0.70))
            path.closeSubpath()
            layer.fillColor = palette.light.cgColor

        case .playSymbol:
            path.move(to: CGPoint(x: size * 0.26, y: size * 0.18))
            path.addLine(to: CGPoint(x: size * 0.82, y: size * 0.50))
            path.addLine(to: CGPoint(x: size * 0.26, y: size * 0.82))
            path.closeSubpath()
            layer.fillColor = palette.light.cgColor

        case .questionMark:
            let textLayer = makeTextOverlay(symbol: "?", size: size, color: palette.light.cgColor)
            layer.addSublayer(textLayer)

        case .exclamationMark:
            let textLayer = makeTextOverlay(symbol: "!", size: size, color: palette.light.cgColor)
            layer.addSublayer(textLayer)

        case .stars:
            let c = CGPoint(x: size * 0.5, y: size * 0.5)
            let rOuter = size * 0.42
            let rInner = size * 0.16
            for i in 0..<8 {
                let angle = CGFloat(i) * .pi / 4 - .pi / 2
                let r = i.isMultiple(of: 2) ? rOuter : rInner
                let pt = CGPoint(x: c.x + cos(angle) * r, y: c.y + sin(angle) * r)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()
            layer.fillColor = palette.light.cgColor

        case .hearts:
            path.move(to: CGPoint(x: size * 0.5, y: size * 0.82))
            path.addCurve(
                to: CGPoint(x: size * 0.14, y: size * 0.38),
                control1: CGPoint(x: size * 0.2, y: size * 0.65),
                control2: CGPoint(x: size * 0.14, y: size * 0.50)
            )
            path.addArc(center: CGPoint(x: size * 0.32, y: size * 0.35), radius: size * 0.18,
                        startAngle: .pi, endAngle: 0, clockwise: false)
            path.addArc(center: CGPoint(x: size * 0.68, y: size * 0.35), radius: size * 0.18,
                        startAngle: .pi, endAngle: 0, clockwise: false)
            path.addCurve(
                to: CGPoint(x: size * 0.5, y: size * 0.82),
                control1: CGPoint(x: size * 0.86, y: size * 0.50),
                control2: CGPoint(x: size * 0.8, y: size * 0.65)
            )
            path.closeSubpath()
            layer.fillColor = NSColor.systemPink.withAlphaComponent(0.9).cgColor

        case .sleepZ:
            let textLayer = makeTextOverlay(symbol: "z", size: size, color: palette.light.cgColor)
            layer.addSublayer(textLayer)
        }

        layer.path = path
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: 1)
        return layer
    }

    private func makeTextOverlay(symbol: String, size: CGFloat, color: CGColor) -> CATextLayer {
        let text = CATextLayer()
        text.frame = CGRect(x: 0, y: 0, width: size, height: size)
        text.string = symbol
        text.fontSize = size * 0.82
        text.alignmentMode = .center
        text.foregroundColor = color
        text.contentsScale = contentsScale
        return text
    }
}
