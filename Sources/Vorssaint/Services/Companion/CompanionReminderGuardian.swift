// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Environmental Anchor Abstraction

enum CompanionEnvironmentAnchorKind: String, Equatable, Sendable {
    case dynamicIslandHome
    case windowEdge
    case windowCorner
    case desktopResting
    case pinnedReminderCloud
}

struct CompanionEnvironmentAnchor: Equatable, Identifiable, Sendable {
    let id: String
    let kind: CompanionEnvironmentAnchorKind
    let displayID: CGDirectDisplayID
    let frame: CGRect
}

// MARK: - Reminder Guardian Coordinator

enum CompanionGuardianSlot: String, CaseIterable, Sendable {
    case left
    case right
    case below
    case above
    case bottomLeft
    case bottomRight
    case topLeft
    case topRight
}

enum CompanionGuardianCoordinator {
    static let defaultPinnedCloudSize = CGSize(width: 264, height: 158)

    static func displayIdentifier(for display: DesktopCompanionDisplay) -> String {
        String(display.id)
    }

    static func normalizedPosition(for center: CGPoint, in display: DesktopCompanionDisplay) -> CGPoint {
        let frame = display.visibleFrame
        guard frame.width > 1, frame.height > 1 else { return CGPoint(x: 0.5, y: 0.5) }
        let nx = PinnedCompanionThought.clampNormalized((center.x - frame.minX) / frame.width)
        let ny = PinnedCompanionThought.clampNormalized((center.y - frame.minY) / frame.height)
        return CGPoint(x: nx, y: ny)
    }

    static func resolvedPinnedScreenFrame(
        for pin: PinnedCompanionThought,
        displays: [DesktopCompanionDisplay],
        cloudSize: CGSize = defaultPinnedCloudSize
    ) -> (display: DesktopCompanionDisplay, center: CGPoint, frame: CGRect)? {
        guard !displays.isEmpty else { return nil }
        let targetDisplay = displays.first(where: { displayIdentifier(for: $0) == pin.displayIdentifier })
            ?? displays.first!
        let bounds = targetDisplay.visibleFrame
        let rawCenter = CGPoint(
            x: bounds.minX + bounds.width * pin.normalizedX,
            y: bounds.minY + bounds.height * pin.normalizedY
        )
        let halfW = cloudSize.width * 0.5 + 6
        let halfH = cloudSize.height * 0.5 + 6
        let minX = min(bounds.midX, bounds.minX + halfW)
        let maxX = max(bounds.midX, bounds.maxX - halfW)
        let minY = min(bounds.midY, bounds.minY + halfH)
        let maxY = max(bounds.midY, bounds.maxY - halfH)
        let clampedCenter = CGPoint(
            x: max(minX, min(maxX, rawCenter.x)).rounded(),
            y: max(minY, min(maxY, rawCenter.y)).rounded()
        )
        let frame = CGRect(
            x: clampedCenter.x - cloudSize.width * 0.5,
            y: clampedCenter.y - cloudSize.height * 0.5,
            width: cloudSize.width,
            height: cloudSize.height
        )
        return (targetDisplay, clampedCenter, frame)
    }

    /// Computes non-overlapping resting points around a pinned reminder cloud's bounds.
    /// Guarantees the companion never sits over the reminder text or interactive controls.
    static func surroundingRestingPoints(
        around cloudFrame: CGRect,
        characterSize: CGFloat,
        displayBounds: CGRect
    ) -> [(slot: CompanionGuardianSlot, point: CGPoint)] {
        let halfChar = max(14, characterSize * 0.55)
        let clearance = halfChar + 14
        let candidates: [(CompanionGuardianSlot, CGPoint)] = [
            (.left, CGPoint(x: cloudFrame.minX - clearance, y: cloudFrame.midY)),
            (.right, CGPoint(x: cloudFrame.maxX + clearance, y: cloudFrame.midY)),
            (.below, CGPoint(x: cloudFrame.midX, y: cloudFrame.minY - clearance)),
            (.above, CGPoint(x: cloudFrame.midX, y: cloudFrame.maxY + clearance)),
            (.bottomLeft, CGPoint(x: cloudFrame.minX - clearance * 0.75, y: cloudFrame.minY - clearance * 0.75)),
            (.bottomRight, CGPoint(x: cloudFrame.maxX + clearance * 0.75, y: cloudFrame.minY - clearance * 0.75)),
            (.topLeft, CGPoint(x: cloudFrame.minX - clearance * 0.75, y: cloudFrame.maxY + clearance * 0.75)),
            (.topRight, CGPoint(x: cloudFrame.maxX + clearance * 0.75, y: cloudFrame.maxY + clearance * 0.75)),
        ]

        let safeRect = displayBounds.insetBy(dx: halfChar + 4, dy: halfChar + 4)
        return candidates.filter { _, point in
            guard safeRect.contains(point) else { return false }
            let companionRect = CGRect(
                x: point.x - halfChar,
                y: point.y - halfChar,
                width: halfChar * 2,
                height: halfChar * 2
            )
            return !companionRect.intersects(cloudFrame.insetBy(dx: 4, dy: 4))
        }
    }

    static func pickNextDestination(
        anchors: [CompanionEnvironmentAnchor],
        currentAnchorID: String?,
        visitedAnchorIDs: [String],
        characterSize: CGFloat,
        displays: [DesktopCompanionDisplay],
        allowMultiDisplay: Bool,
        currentDisplayID: CGDirectDisplayID?,
        randomUnit: () -> Double = { Double.random(in: 0...1) }
    ) -> (anchor: CompanionEnvironmentAnchor, point: CGPoint, display: DesktopCompanionDisplay)? {
        let pinnedAnchors = anchors.filter { $0.kind == .pinnedReminderCloud }
        guard !pinnedAnchors.isEmpty else { return nil }

        let permittedAnchors: [CompanionEnvironmentAnchor]
        if allowMultiDisplay || currentDisplayID == nil {
            permittedAnchors = pinnedAnchors
        } else {
            let sameDisplay = pinnedAnchors.filter { $0.displayID == currentDisplayID }
            permittedAnchors = sameDisplay.isEmpty ? pinnedAnchors : sameDisplay
        }

        let selectedAnchor: CompanionEnvironmentAnchor
        if let currentAnchorID,
           let current = permittedAnchors.first(where: { $0.id == currentAnchorID }),
           permittedAnchors.count == 1 || randomUnit() < 0.65 {
            selectedAnchor = current
        } else {
            let unvisited = permittedAnchors.filter { !visitedAnchorIDs.contains($0.id) }
            let pool = unvisited.isEmpty ? permittedAnchors : unvisited
            let idx = min(pool.count - 1, max(0, Int(floor(randomUnit() * Double(pool.count)))))
            selectedAnchor = pool[idx]
        }

        guard let display = displays.first(where: { $0.id == selectedAnchor.displayID }) ?? displays.first else {
            return nil
        }

        let spots = surroundingRestingPoints(
            around: selectedAnchor.frame,
            characterSize: characterSize,
            displayBounds: display.visibleFrame
        )
        if !spots.isEmpty {
            let idx = min(spots.count - 1, max(0, Int(floor(randomUnit() * Double(spots.count)))))
            return (selectedAnchor, spots[idx].point, display)
        }

        // Fallback if cloud is tightly cornered: clamp near cloud center on visibleFrame.
        let fallback = display.clampCenter(
            CGPoint(x: selectedAnchor.frame.midX, y: selectedAnchor.frame.minY - max(24, characterSize)),
            characterSize: characterSize
        )
        return (selectedAnchor, fallback, display)
    }
}
