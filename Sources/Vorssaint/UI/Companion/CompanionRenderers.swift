// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import QuartzCore

/// Renderer-neutral interface implemented by both `CompanionPixelRenderer` and `CompanionVectorRenderer`.
protocol CompanionRenderer: AnyObject {
    var rootLayer: CALayer { get }
    func configure(pack: CharacterPack, size: CGFloat, backingScale: CGFloat, paletteID: String?)
    func apply(pose: [String: [Double]],
               expression: CompanionExpressionState,
               facing: CompanionFacingDirection,
               reducedMotion: Bool)
    func setWearableState(_ state: AudioWearableRenderState)
    func reset()
}

extension CompanionRenderer {
    func setWearableState(_ state: AudioWearableRenderState) {}
}

/// Wraps Vorssaint's built-in `NotchMascotRig` so the legacy minimal/robot mascot
/// renders through the exact same `CompanionRenderer` protocol as character packs.
final class CompanionVectorRenderer: CompanionRenderer {
    let rig = NotchMascotRig()
    var rootLayer: CALayer { rig.root }

    private var look: NotchMascotLook = .standard
    private var mood: NotchMascotMood = .idle
    private var currentSize: CGFloat = 36
    private var backingScale: CGFloat = 2

    func updateLook(_ look: NotchMascotLook, mood: NotchMascotMood) {
        self.look = look
        self.mood = mood
        rig.setMood(mood, animated: false)
    }

    func configure(pack: CharacterPack, size: CGFloat, backingScale: CGFloat, paletteID: String?) {
        self.currentSize = size
        self.backingScale = max(1, backingScale)
        rig.configure(look: look, size: size, contentsScale: self.backingScale)
    }

    func apply(pose: [String: [Double]],
               expression: CompanionExpressionState,
               facing: CompanionFacingDirection,
               reducedMotion: Bool) {
        rig.reduceMotion = reducedMotion
        let mappedMood = Self.mapExpressionToMood(expression.expression, fallback: mood)
        if rig.mood != mappedMood {
            rig.setMood(mappedMood, animated: !reducedMotion)
        }
        let gazeDelta = CGPoint(x: expression.gaze.x * 0.08, y: expression.gaze.y * 0.06)
        if gazeDelta == .zero {
            rig.lookAhead()
        } else {
            rig.attend(to: gazeDelta, hold: 0.4)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let rootTuple = pose["root"], rootTuple.count == 6 {
            let flip: CGFloat = facing == .left ? -1 : 1
            var t = CATransform3DIdentity
            t = CATransform3DTranslate(t, CGFloat(rootTuple[0]) * 0.25, -CGFloat(rootTuple[1]) * 0.25, 0)
            t = CATransform3DScale(t, CGFloat(rootTuple[3]) * flip, CGFloat(rootTuple[4]), 1)
            rig.root.transform = t
            rig.root.opacity = Float(rootTuple[5])
        }
        CATransaction.commit()
    }

    func reset() {
        rig.reset(to: .idle)
    }

    func setWearableState(_ state: AudioWearableRenderState) {
        rig.setWearableState(state)
    }

    private static func mapExpressionToMood(_ expr: CompanionExpression, fallback: NotchMascotMood) -> NotchMascotMood {
        switch expr {
        case .neutral: return fallback
        case .happy, .excited, .playful: return .happy
        case .affectionate: return .love
        case .curious, .lookingLeft, .lookingRight, .lookingUp, .lookingDown: return .searching
        case .surprised: return .surprised
        case .confused: return .confused
        case .focused: return .thinking
        case .determined: return .determined
        case .bored, .tired, .sleepy: return .sleepy
        case .winking: return .wink
        case .blinking: return fallback
        }
    }
}
