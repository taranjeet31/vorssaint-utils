// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Event-driven desktop window & active application observer.
/// Uses `NSWorkspace` notifications, `AXObserver` (only when Accessibility is
/// already granted — never prompts), and bounded `CGWindowListCopyWindowInfo`
/// refreshes on discrete events. Stops all observation when disabled or suspended.
final class DesktopCompanionWindowTracker {
    var onActiveAppChanged: ((Int32, String?) -> Void)?
    var onWindowsUpdated: (([DesktopCompanionWindowInfo]) -> Void)?
    var onNewWindowDiscovered: ((DesktopCompanionWindowInfo) -> Void)?
    var onAttachedWindowChanged: ((DesktopCompanionWindowInfo?) -> Void)?

    private(set) var isRunning = false
    private(set) var attachedWindowID: CGWindowID?

    private var workspaceObservers: [NSObjectProtocol] = []
    private var axObserver: AXObserver?
    private var observedPID: Int32 = 0

    private var creationDebounceWork: DispatchWorkItem?
    private var geometryCoalesceWork: DispatchWorkItem?
    private var pendingNewWindowID: CGWindowID?
    private var pendingNewWindowFrame: CGRect?
    private var knownWindowIDs: Set<CGWindowID> = []

    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private let ownBundleID = Bundle.main.bundleIdentifier

    var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        let ws = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                self?.handleAppActivated(note)
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleSnapshotRefresh(delay: 0.35, checkNewWindows: true)
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                self?.handleAppTerminated(note)
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleSnapshotRefresh(delay: 0.15, checkNewWindows: false)
            }
        )

        if let front = NSWorkspace.shared.frontmostApplication {
            onActiveAppChanged?(front.processIdentifier, front.bundleIdentifier)
            installAXObserverIfTrusted(for: front.processIdentifier)
        }
        refreshWindowSnapshot(checkNewWindows: false)
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        let ws = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            ws.removeObserver(token)
        }
        workspaceObservers.removeAll()
        tearDownAXObserver()
        creationDebounceWork?.cancel()
        creationDebounceWork = nil
        geometryCoalesceWork?.cancel()
        geometryCoalesceWork = nil
        pendingNewWindowID = nil
        pendingNewWindowFrame = nil
        attachedWindowID = nil
    }

    func setAttachedWindowID(_ windowID: CGWindowID?) {
        attachedWindowID = windowID
    }

    // MARK: - Workspace Handlers

    private func handleAppActivated(_ note: Notification) {
        guard isRunning else { return }
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        onActiveAppChanged?(pid, app.bundleIdentifier)
        installAXObserverIfTrusted(for: pid)
        // Do not assume activation alone created a new window; refresh snapshot without triggering new-window curiosity.
        scheduleSnapshotRefresh(delay: 0.12, checkNewWindows: false)
    }

    private func handleAppTerminated(_ note: Notification) {
        guard isRunning else { return }
        if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app.processIdentifier == observedPID {
            tearDownAXObserver()
        }
        scheduleSnapshotRefresh(delay: 0.1, checkNewWindows: false)
    }

    // MARK: - AXObserver (Only when already granted)

    private func installAXObserverIfTrusted(for pid: Int32) {
        guard isRunning, pid > 0, pid != ownPID else {
            tearDownAXObserver()
            return
        }
        guard isAccessibilityGranted else {
            tearDownAXObserver()
            return
        }
        if observedPID == pid, axObserver != nil { return }
        tearDownAXObserver()

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let tracker = Unmanaged<DesktopCompanionWindowTracker>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            DispatchQueue.main.async {
                tracker.handleAXNotification(name)
            }
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let notifications = [
            kAXWindowCreatedNotification,
            kAXFocusedWindowChangedNotification,
            kAXWindowMovedNotification,
            kAXWindowResizedNotification,
            kAXWindowMiniaturizedNotification,
            kAXUIElementDestroyedNotification,
        ]
        for name in notifications {
            AXObserverAddNotification(observer, appElement, name as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.axObserver = observer
        self.observedPID = pid
    }

    private func tearDownAXObserver() {
        if let observer = axObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        axObserver = nil
        observedPID = 0
    }

    private func handleAXNotification(_ name: String) {
        guard isRunning else { return }
        switch name {
        case kAXWindowCreatedNotification:
            scheduleSnapshotRefresh(delay: 0.35, checkNewWindows: true)
        case kAXWindowMovedNotification, kAXWindowResizedNotification:
            scheduleGeometryCoalesce()
        case kAXWindowMiniaturizedNotification, kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification:
            scheduleSnapshotRefresh(delay: 0.12, checkNewWindows: false)
        default:
            break
        }
    }

    // MARK: - Debounced / Coalesced Geometry Refresh

    private func scheduleSnapshotRefresh(delay: TimeInterval, checkNewWindows: Bool) {
        creationDebounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshWindowSnapshot(checkNewWindows: checkNewWindows)
        }
        creationDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleGeometryCoalesce() {
        guard attachedWindowID != nil else { return }
        geometryCoalesceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshAttachedWindowGeometry()
        }
        geometryCoalesceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func refreshAttachedWindowGeometry() {
        guard isRunning, let targetID = attachedWindowID else { return }
        let windows = enumerateOnScreenWindows()
        onWindowsUpdated?(windows)
        let match = windows.first(where: { $0.windowID == targetID })
        onAttachedWindowChanged?(match)
    }

    private func refreshWindowSnapshot(checkNewWindows: Bool) {
        guard isRunning else { return }
        let windows = enumerateOnScreenWindows()
        onWindowsUpdated?(windows)
        if let targetID = attachedWindowID {
            onAttachedWindowChanged?(windows.first(where: { $0.windowID == targetID }))
        }

        let currentIDs = Set(windows.map(\.windowID))
        if checkNewWindows {
            let appeared = windows.filter { !knownWindowIDs.contains($0.windowID) && $0.ownerPID != ownPID }
            if let candidate = appeared.first {
                verifyWindowStabilityThenNotify(candidate)
            }
        }
        knownWindowIDs = currentIDs
    }

    private func verifyWindowStabilityThenNotify(_ candidate: DesktopCompanionWindowInfo) {
        pendingNewWindowID = candidate.windowID
        pendingNewWindowFrame = candidate.frame
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.isRunning, self.pendingNewWindowID == candidate.windowID else { return }
            let windows = self.enumerateOnScreenWindows()
            guard let latest = windows.first(where: { $0.windowID == candidate.windowID }),
                  let previousFrame = self.pendingNewWindowFrame else { return }
            let dx = abs(latest.frame.origin.x - previousFrame.origin.x)
            let dy = abs(latest.frame.origin.y - previousFrame.origin.y)
            let dw = abs(latest.frame.width - previousFrame.width)
            let dh = abs(latest.frame.height - previousFrame.height)
            // Only notify if window geometry has stabilized (not actively being dragged/resized).
            if dx < 4 && dy < 4 && dw < 4 && dh < 4 {
                self.onNewWindowDiscovered?(latest)
            }
        }
    }

    /// Bounded on-screen window enumeration converting CG global top-left coordinates
    /// into AppKit global bottom-left (+Y up) coordinates.
    private func enumerateOnScreenWindows() -> [DesktopCompanionWindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var bundleByPID: [Int32: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let bundle = app.bundleIdentifier {
                bundleByPID[app.processIdentifier] = bundle
            }
        }

        var results: [DesktopCompanionWindowInfo] = []
        results.reserveCapacity(min(32, list.count))
        for entry in list {
            guard let windowNumber = entry[kCGWindowNumber as String] as? NSNumber,
                  let ownerPIDNumber = entry[kCGWindowOwnerPID as String] as? NSNumber,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            let pid = ownerPIDNumber.int32Value
            if pid == ownPID { continue }
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            if layer != 0 { continue }
            let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            if alpha <= 0.05 { continue }

            let bundle = bundleByPID[pid]
            if let ownBundleID, bundle == ownBundleID { continue }

            // Convert CG top-left origin to AppKit bottom-left origin using primary screen height.
            let appKitY = primaryHeight - cgRect.origin.y - cgRect.height
            let appKitFrame = CGRect(x: cgRect.origin.x, y: appKitY, width: cgRect.width, height: cgRect.height)
            let isOnScreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? true
            let title = entry[kCGWindowName as String] as? String

            results.append(DesktopCompanionWindowInfo(
                windowID: CGWindowID(windowNumber.uint32Value),
                ownerPID: pid,
                bundleIdentifier: bundle,
                title: title,
                frame: appKitFrame,
                isMinimized: false,
                isOnScreen: isOnScreen,
                isFullscreen: false,
                layer: layer
            ))
            if results.count >= 32 { break }
        }
        return results
    }
}
