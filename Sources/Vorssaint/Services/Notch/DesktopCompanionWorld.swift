// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Display Behavior Preferences

enum DesktopCompanionDisplayMode: String, CaseIterable, Identifiable {
    case followActive
    case exploreAll
    case primaryOnly
    case pinned

    var id: String { rawValue }
}

// MARK: - Window Representation & Attachment

struct DesktopCompanionWindowInfo: Equatable, Identifiable {
    let windowID: CGWindowID
    let ownerPID: Int32
    let bundleIdentifier: String?
    let title: String?
    let frame: CGRect
    let isMinimized: Bool
    let isOnScreen: Bool
    let isFullscreen: Bool
    let layer: Int

    var id: CGWindowID { windowID }

    var isValidGeometry: Bool {
        frame.width >= 140 && frame.height >= 90 && frame.width.isFinite && frame.height.isFinite
            && frame.origin.x.isFinite && frame.origin.y.isFinite
    }
}

struct DesktopCompanionWindowAttachment: Equatable {
    let windowID: CGWindowID
    let ownerPID: Int32
    /// Horizontal offset from `windowFrame.minX` as a ratio `0...1` (avoiding top-left traffic lights).
    let normalizedX: CGFloat
    /// Vertical offset above `windowFrame.maxY` (in AppKit +Y up coordinates).
    let verticalOffset: CGFloat
    var lastWindowFrame: CGRect
    var displayID: CGDirectDisplayID

    func resolvedCenter(characterSize: CGFloat, on display: DesktopCompanionDisplay) -> CGPoint {
        let clampedRatio = max(0.32, min(0.88, normalizedX))
        let x = lastWindowFrame.minX + lastWindowFrame.width * clampedRatio
        let y = lastWindowFrame.maxY + verticalOffset
        return display.clampCenter(CGPoint(x: x, y: y), characterSize: characterSize)
    }
}

// MARK: - Multi-Display Routing

enum DesktopCompanionCrossDisplayRoute: Equatable {
    case sameDisplay(displayID: CGDirectDisplayID, destination: CGPoint)
    case continuous(targetDisplayID: CGDirectDisplayID, destination: CGPoint)
    case portalTransition(exitPoint: CGPoint, entryPoint: CGPoint,
                          sourceDisplayID: CGDirectDisplayID, targetDisplayID: CGDirectDisplayID,
                          destination: CGPoint)
}

// MARK: - Desktop World Model

struct DesktopCompanionWorldModel {
    private(set) var displays: [DesktopCompanionDisplay] = []
    private(set) var companionPosition: CGPoint?
    private(set) var activeDisplayID: CGDirectDisplayID?
    private(set) var pointerPosition: CGPoint?
    private(set) var activeAppPID: Int32?
    private(set) var activeAppBundleID: String?
    private(set) var focusedWindow: DesktopCompanionWindowInfo?
    private(set) var eligibleWindows: [DesktopCompanionWindowInfo] = []
    private(set) var attachment: DesktopCompanionWindowAttachment?
    private(set) var userIdleDuration: TimeInterval = 0

    /// Recently visited window IDs mapped to expiration timestamp.
    private(set) var recentlyVisitedWindows: [CGWindowID: TimeInterval] = [:]
    /// Candidate display ID waiting out the display-switch dwell period.
    private(set) var pendingActiveDisplayID: CGDirectDisplayID?
    private(set) var pendingActiveDisplaySince: TimeInterval?

    static let excludedBundlePrefixes: [String] = [
        "com.vorssaint.",
        "com.apple.SecurityAgent",
        "com.apple.CoreAuthUI",
        "com.apple.UserNotificationCenter",
        "com.apple.loginwindow",
        "com.apple.authorizationhost",
        "com.apple.notificationcenterui",
    ]

    mutating func updateDisplays(_ newDisplays: [DesktopCompanionDisplay]) {
        displays = newDisplays
    }

    mutating func updateCompanionPosition(_ position: CGPoint?, displayID: CGDirectDisplayID?) {
        companionPosition = position
        if let displayID {
            activeDisplayID = displayID
        }
    }

    mutating func updatePointerPosition(_ point: CGPoint?) {
        pointerPosition = point
    }

    mutating func updateUserIdleDuration(_ idle: TimeInterval) {
        userIdleDuration = max(0, idle)
    }

    mutating func updateActiveApp(pid: Int32?, bundleID: String?) {
        activeAppPID = pid
        activeAppBundleID = bundleID
    }

    mutating func updateWindows(_ windows: [DesktopCompanionWindowInfo],
                                ownPID: Int32,
                                ownBundleID: String?) {
        let filtered = windows.filter {
            Self.isEligibleWindow($0, ownPID: ownPID, ownBundleID: ownBundleID, in: displays)
        }
        eligibleWindows = filtered
        if let activeAppPID {
            focusedWindow = filtered.first(where: { $0.ownerPID == activeAppPID })
        } else {
            focusedWindow = filtered.first
        }
    }

    mutating func markWindowVisited(_ windowID: CGWindowID, at now: TimeInterval, cooldown: TimeInterval = 180) {
        recentlyVisitedWindows[windowID] = now + cooldown
        // Prune expired entries.
        recentlyVisitedWindows = recentlyVisitedWindows.filter { $0.value > now }
    }

    func hasRecentlyVisitedWindow(_ windowID: CGWindowID, at now: TimeInterval) -> Bool {
        if let until = recentlyVisitedWindows[windowID] {
            return until > now
        }
        return false
    }

    /// Eligibility filter avoiding Vorssaint panels, system auth/permission dialogs,
    /// minimized/invisible windows, and invalid geometries.
    static func isEligibleWindow(_ window: DesktopCompanionWindowInfo,
                                 ownPID: Int32,
                                 ownBundleID: String?,
                                 in displays: [DesktopCompanionDisplay]) -> Bool {
        guard window.ownerPID != ownPID else { return false }
        if let bundle = window.bundleIdentifier {
            if let ownBundleID, bundle == ownBundleID { return false }
            if excludedBundlePrefixes.contains(where: { bundle.hasPrefix($0) }) { return false }
        }
        guard !window.isMinimized, window.isOnScreen, !window.isFullscreen,
              window.layer == 0, window.isValidGeometry else {
            return false
        }
        return displays.contains { $0.visibleFrame.intersects(window.frame) }
    }

    /// Safe landing location along a window's upper edge, avoiding top-left window
    /// controls (`minX + 0...28%`) and keeping inside the host display's safe bounds.
    static func landingPoint(on window: DesktopCompanionWindowInfo,
                             in displays: [DesktopCompanionDisplay],
                             characterSize: CGFloat,
                             randomRatio: Double = 0.62) -> (point: CGPoint, display: DesktopCompanionDisplay, attachment: DesktopCompanionWindowAttachment)? {
        guard let display = displayContaining(window.frame, in: displays) else { return nil }
        let ratio = CGFloat(max(0.34, min(0.84, randomRatio)))
        let verticalOffset = characterSize * 0.45 + 4
        let raw = CGPoint(
            x: window.frame.minX + window.frame.width * ratio,
            y: window.frame.maxY + verticalOffset
        )
        let safeBounds = display.safeCenterBounds(characterSize: characterSize)
        // Ensure the landing point actually sits near the window's top edge rather than
        // being clamped far away if the window is maximized against the menu bar.
        let clamped: CGPoint
        if raw.y > safeBounds.maxY {
            // Rest just inside the top-right safe margin of the window instead of the menu bar.
            clamped = display.clampCenter(
                CGPoint(x: window.frame.maxX - characterSize * 0.85, y: safeBounds.maxY),
                characterSize: characterSize
            )
        } else {
            clamped = display.clampCenter(raw, characterSize: characterSize)
        }
        let attachment = DesktopCompanionWindowAttachment(
            windowID: window.windowID,
            ownerPID: window.ownerPID,
            normalizedX: ratio,
            verticalOffset: verticalOffset,
            lastWindowFrame: window.frame,
            displayID: display.id
        )
        return (clamped, display, attachment)
    }

    mutating func attach(to attachment: DesktopCompanionWindowAttachment) {
        self.attachment = attachment
    }

    mutating func detachWindow() {
        attachment = nil
    }

    /// Updates an attached window's position when its geometry changes, or detaches
    /// if the window minimized, closed, or became ineligible.
    mutating func reconcileAttachment(with updatedWindow: DesktopCompanionWindowInfo?,
                                      characterSize: CGFloat) -> (center: CGPoint, display: DesktopCompanionDisplay)? {
        guard var current = attachment else { return nil }
        guard let updatedWindow,
              updatedWindow.windowID == current.windowID,
              !updatedWindow.isMinimized,
              updatedWindow.isOnScreen,
              !updatedWindow.isFullscreen,
              updatedWindow.isValidGeometry,
              let display = Self.displayContaining(updatedWindow.frame, in: displays) else {
            attachment = nil
            return nil
        }
        current.lastWindowFrame = updatedWindow.frame
        current.displayID = display.id
        attachment = current
        let center = current.resolvedCenter(characterSize: characterSize, on: display)
        return (center, display)
    }

    // MARK: - Multi-Display Selection & Migration

    static func displayContaining(_ rect: CGRect, in displays: [DesktopCompanionDisplay]) -> DesktopCompanionDisplay? {
        var best: (display: DesktopCompanionDisplay, area: CGFloat)?
        for display in displays {
            let intersection = display.frame.intersection(rect)
            if !intersection.isNull {
                let area = intersection.width * intersection.height
                if best == nil || area > best!.area {
                    best = (display, area)
                }
            }
        }
        return best?.display
    }

    static func displayContaining(point: CGPoint, in displays: [DesktopCompanionDisplay]) -> DesktopCompanionDisplay? {
        displays.first(where: { $0.frame.contains(point) })
    }

    /// Determines the user's currently active display from focused window geometry
    /// first, then pointer position, falling back to primary.
    func inferredActiveDisplayID() -> CGDirectDisplayID? {
        if let focused = focusedWindow,
           let winDisplay = Self.displayContaining(focused.frame, in: displays) {
            return winDisplay.id
        }
        if let pointerPosition,
           let ptrDisplay = Self.displayContaining(point: pointerPosition, in: displays) {
            return ptrDisplay.id
        }
        return displays.first(where: { $0.isPrimary })?.id ?? displays.first?.id
    }

    /// Evaluates whether the companion should migrate to a newly active display after
    /// a stable dwell period (`dwellSeconds`, e.g. 2–5s).
    mutating func evaluateDisplayMigration(mode: DesktopCompanionDisplayMode,
                                           pinnedDisplayID: CGDirectDisplayID?,
                                           dwellSeconds: TimeInterval,
                                           at now: TimeInterval) -> DesktopCompanionDisplay? {
        guard !displays.isEmpty else { return nil }

        let targetID: CGDirectDisplayID?
        switch mode {
        case .primaryOnly:
            targetID = displays.first(where: { $0.isPrimary })?.id ?? displays.first?.id
        case .pinned:
            if let pinnedDisplayID, displays.contains(where: { $0.id == pinnedDisplayID }) {
                targetID = pinnedDisplayID
            } else {
                targetID = displays.first(where: { $0.isPrimary })?.id ?? displays.first?.id
            }
        case .followActive:
            targetID = inferredActiveDisplayID()
        case .exploreAll:
            targetID = inferredActiveDisplayID()
        }

        guard let desiredID = targetID, desiredID != activeDisplayID else {
            pendingActiveDisplayID = nil
            pendingActiveDisplaySince = nil
            return nil
        }

        if pendingActiveDisplayID != desiredID {
            pendingActiveDisplayID = desiredID
            pendingActiveDisplaySince = now
            return nil
        }

        if let since = pendingActiveDisplaySince, now - since >= dwellSeconds {
            pendingActiveDisplayID = nil
            pendingActiveDisplaySince = nil
            return displays.first(where: { $0.id == desiredID })
        }
        return nil
    }

    /// True if two displays share a physically contiguous edge with non-trivial overlap
    /// (allowing smooth continuous flight across the bezel).
    static func displaysShareAccessibleEdge(_ a: DesktopCompanionDisplay,
                                            _ b: DesktopCompanionDisplay,
                                            tolerance: CGFloat = 4) -> Bool {
        if a.id == b.id { return true }
        let xOverlap = min(a.visibleFrame.maxX, b.visibleFrame.maxX) - max(a.visibleFrame.minX, b.visibleFrame.minX)
        let yOverlap = min(a.visibleFrame.maxY, b.visibleFrame.maxY) - max(a.visibleFrame.minY, b.visibleFrame.minY)
        let touchHorizontal = (abs(a.frame.maxX - b.frame.minX) <= tolerance || abs(b.frame.maxX - a.frame.minX) <= tolerance)
            && yOverlap >= 48
        let touchVertical = (abs(a.frame.maxY - b.frame.minY) <= tolerance || abs(b.frame.maxY - a.frame.minY) <= tolerance)
            && xOverlap >= 48
        return touchHorizontal || touchVertical
    }

    /// Plans a route from `start` on `source` to `destination` on `target`,
    /// using continuous flight across touching edges or a portal exit/entry when
    /// displays have a virtual gap or mirrored/incompatible geometry.
    static func planCrossDisplayRoute(from start: CGPoint,
                                      source: DesktopCompanionDisplay,
                                      to destination: CGPoint,
                                      target: DesktopCompanionDisplay,
                                      characterSize: CGFloat) -> DesktopCompanionCrossDisplayRoute {
        let clampedDest = target.clampCenter(destination, characterSize: characterSize)
        if source.id == target.id {
            return .sameDisplay(displayID: target.id, destination: clampedDest)
        }
        if displaysShareAccessibleEdge(source, target) {
            return .continuous(targetDisplayID: target.id, destination: clampedDest)
        }
        let sourceBounds = source.safeCenterBounds(characterSize: characterSize)
        let targetBounds = target.safeCenterBounds(characterSize: characterSize)
        let exitX = clampedDest.x < start.x ? sourceBounds.minX : sourceBounds.maxX
        let exitPoint = CGPoint(x: exitX, y: max(sourceBounds.minY, min(sourceBounds.maxY, start.y)))
        let entryX = clampedDest.x < start.x ? targetBounds.maxX : targetBounds.minX
        let entryPoint = CGPoint(x: entryX, y: max(targetBounds.minY, min(targetBounds.maxY, clampedDest.y)))
        return .portalTransition(
            exitPoint: exitPoint,
            entryPoint: entryPoint,
            sourceDisplayID: source.id,
            targetDisplayID: target.id,
            destination: clampedDest
        )
    }
}
