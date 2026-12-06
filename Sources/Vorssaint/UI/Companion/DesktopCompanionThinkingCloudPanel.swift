// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

private final class ThinkingCloudNonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private enum ThinkingCloudBubbleAsset: String {
    case cloud = "cloud-bubble-pixel"
    case thought = "thought-bubble-pixel"

    var defaultDisplaySize: CGSize {
        switch self {
        case .cloud: return CGSize(width: 264, height: 202)
        case .thought: return CGSize(width: 236, height: 240)
        }
    }

    func contentInsets(mirrored: Bool) -> EdgeInsets {
        switch self {
        case .cloud:
            return EdgeInsets(
                top: 40,
                leading: mirrored ? 44 : 30,
                bottom: 68,
                trailing: mirrored ? 30 : 44
            )
        case .thought:
            return EdgeInsets(top: 34, leading: 34, bottom: 130, trailing: 34)
        }
    }

    static func select(for item: CompanionThoughtItem) -> ThinkingCloudBubbleAsset {
        if item.kind == .reminder || item.text.count > 52 {
            return .cloud
        }
        return .thought
    }
}

private final class ThinkingCloudBubbleImageCache {
    static let shared = ThinkingCloudBubbleImageCache()
    private let lock = NSLock()
    private var cache: [ThinkingCloudBubbleAsset: NSImage] = [:]

    func image(for asset: ThinkingCloudBubbleAsset) -> NSImage? {
        lock.lock()
        if let cached = cache[asset] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("Images/\(asset.rawValue).svg"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/Images/\(asset.rawValue).svg"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("thought-cloud/\(asset.rawValue).svg"),
        ]
        guard let url = candidates.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            return nil
        }

        let targetSize = asset.defaultDisplaySize
        let canvas = asset == .cloud ? CGSize(width: 896, height: 686) : CGSize(width: 775, height: 787.5)
        let scale = (targetSize.width * 2.0) / canvas.width
        guard let cg = CompanionSVGFragmentRasterizer.rasterizeSVGFile(
            at: url,
            canvasSize: canvas,
            scale: scale
        ) else {
            return nil
        }
        let nsImage = NSImage(cgImage: cg, size: targetSize)
        lock.lock()
        cache[asset] = nsImage
        lock.unlock()
        return nsImage
    }
}

private struct ThinkingCloudBubbleView: View {
    let item: CompanionThoughtItem
    let asset: ThinkingCloudBubbleAsset
    let bubbleImage: NSImage?
    let mirrorHorizontally: Bool
    let isChecked: Bool
    let isPinned: Bool
    let onToggleReminder: () -> Void
    let onPinToggle: (() -> Void)?
    let onDismiss: () -> Void

    var body: some View {
        let size = asset.defaultDisplaySize
        let insets = isPinned
            ? EdgeInsets(top: 24, leading: 26, bottom: 24, trailing: 26)
            : asset.contentInsets(mirrored: mirrorHorizontally)

        ZStack {
            if isPinned {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.97))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color(white: 0.16), lineWidth: 2.5)
                    )
                    .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 4)
                    .frame(width: size.width - 16, height: size.height - 52)
            } else if let bubbleImage {
                Image(nsImage: bubbleImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(x: mirrorHorizontally ? -1 : 1, y: 1)
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.black, lineWidth: 2))
                    .frame(width: size.width, height: size.height - 30)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: item.kind.symbolName)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(kindColor)
                    Text(item.kind.displayName.uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.5)
                        .foregroundStyle(kindColor)
                    Spacer(minLength: 4)
                    if item.kind == .reminder {
                        if let onPinToggle {
                            Button(action: onPinToggle) {
                                Image(systemName: isPinned ? "pin.fill" : "pin")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(isPinned ? Color.accentColor : Color.black.opacity(0.45))
                                    .padding(2)
                            }
                            .buttonStyle(.plain)
                            .help(isPinned ? "Unpin reminder" : "Pin reminder to desktop")
                        }
                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.black.opacity(0.45))
                                .padding(2)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(alignment: .top, spacing: 6) {
                    if item.kind == .reminder {
                        Button(action: onToggleReminder) {
                            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(isChecked ? Color.accentColor : Color.black.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 1)
                    }

                    Text(item.text)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(isChecked ? 0.45 : 0.88))
                        .strikethrough(item.kind == .reminder && isChecked, color: Color.black.opacity(0.45))
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(insets)
            .frame(width: size.width, height: isPinned ? (size.height - 52) : size.height, alignment: .center)
        }
        .frame(width: size.width, height: isPinned ? (size.height - 44) : size.height)
    }

    private var kindColor: Color {
        switch item.kind {
        case .reminder: return Color(red: 0.12, green: 0.38, blue: 0.85)
        case .quote: return Color(red: 0.45, green: 0.20, blue: 0.78)
        case .motivation: return Color(red: 0.85, green: 0.38, blue: 0.05)
        case .cheeringUp: return Color(red: 0.82, green: 0.18, blue: 0.45)
        }
    }
}

/// Hosts a pixel-art thinking/speech cloud anchored either to the desktop companion
/// or pinned persistently to a user-selected desktop location.
final class DesktopCompanionThinkingCloudPanel {
    private let panel: ThinkingCloudNonActivatingPanel
    private var dismissWorkItem: DispatchWorkItem?
    private(set) var currentItem: CompanionThoughtItem?
    private(set) var pinID: UUID?
    private var currentAsset: ThinkingCloudBubbleAsset = .thought
    private var isChecked: Bool = false
    private var isPinned: Bool = false
    private var mirrorHorizontally: Bool = false
    private var onToggleReminder: ((CompanionThoughtItem) -> Void)?
    private var onPinToggle: ((CompanionThoughtItem, CGRect) -> Void)?
    private var onDismissRequested: ((CompanionThoughtItem) -> Void)?
    private var onDragMoved: ((CGPoint) -> Void)?
    private var onDragEnded: ((CGPoint) -> Void)?

    var isVisible: Bool { panel.isVisible }
    var panelFrame: CGRect { panel.frame }
    var displaySize: CGSize {
        let base = currentAsset.defaultDisplaySize
        return isPinned ? CGSize(width: base.width, height: base.height - 44) : base
    }

    init() {
        panel = ThinkingCloudNonActivatingPanel(
            contentRect: CGRect(x: 0, y: 0, width: 248, height: 228),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    }

    func show(item: CompanionThoughtItem,
              companionCenter: CGPoint,
              characterSize: CGFloat,
              displayBounds: CGRect,
              autoDismissSeconds: TimeInterval = 6.5,
              reduceMotion: Bool,
              onToggleReminder: @escaping (CompanionThoughtItem) -> Void,
              onPinToggle: ((CompanionThoughtItem, CGRect) -> Void)? = nil,
              onDismissRequested: ((CompanionThoughtItem) -> Void)? = nil) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil

        self.pinID = nil
        self.isPinned = false
        self.currentItem = item
        self.currentAsset = ThinkingCloudBubbleAsset.select(for: item)
        self.isChecked = item.isCompleted
        self.onToggleReminder = onToggleReminder
        self.onPinToggle = onPinToggle
        self.onDismissRequested = onDismissRequested
        self.onDragMoved = nil
        self.onDragEnded = nil
        self.mirrorHorizontally = companionCenter.x > displayBounds.midX

        // Reminders allow clicking controls; quotes/motivations/cheering-up are click-through
        panel.ignoresMouseEvents = item.kind != .reminder
        panel.isMovableByWindowBackground = false

        renderContent()
        positionPanel(near: companionCenter, characterSize: characterSize, displayBounds: displayBounds)

        if !panel.isVisible {
            panel.alphaValue = reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    panel.animator().alphaValue = 1
                }
            }
        }

        if item.kind.autoDismisses {
            let work = DispatchWorkItem { [weak self] in
                self?.hide(animated: !reduceMotion)
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + autoDismissSeconds, execute: work)
        }
    }

    func showPinned(pinID: UUID,
                    item: CompanionThoughtItem,
                    center: CGPoint,
                    displayBounds: CGRect,
                    reduceMotion: Bool,
                    onToggleReminder: @escaping (CompanionThoughtItem) -> Void,
                    onUnpin: @escaping (CompanionThoughtItem) -> Void,
                    onDismiss: @escaping (CompanionThoughtItem) -> Void,
                    onMoved: @escaping (CGPoint) -> Void,
                    onEnded: @escaping (CGPoint) -> Void) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil

        self.pinID = pinID
        self.isPinned = true
        self.currentItem = item
        self.currentAsset = ThinkingCloudBubbleAsset.select(for: item)
        self.isChecked = item.isCompleted
        self.onToggleReminder = onToggleReminder
        self.onPinToggle = { item, _ in onUnpin(item) }
        self.onDismissRequested = onDismiss
        self.onDragMoved = onMoved
        self.onDragEnded = onEnded
        self.mirrorHorizontally = false

        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = false

        renderContent()
        positionPinnedPanel(center: center, displayBounds: displayBounds)

        if !panel.isVisible {
            panel.alphaValue = reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    panel.animator().alphaValue = 1
                }
            }
        }
    }

    func positionPinnedPanel(center: CGPoint, displayBounds: CGRect) {
        let size = displaySize
        let rawX = center.x - size.width * 0.5
        let rawY = center.y - size.height * 0.5
        let clampedX = max(displayBounds.minX + 6, min(displayBounds.maxX - size.width - 6, rawX))
        let clampedY = max(displayBounds.minY + 6, min(displayBounds.maxY - size.height - 6, rawY))
        let targetOrigin = CGPoint(x: clampedX.rounded(), y: clampedY.rounded())
        if panel.frame.origin != targetOrigin {
            panel.setFrameOrigin(targetOrigin)
        }
    }

    func updateAnchor(companionCenter: CGPoint, characterSize: CGFloat, displayBounds: CGRect) {
        guard panel.isVisible else { return }
        let shouldMirror = companionCenter.x > displayBounds.midX
        if shouldMirror != mirrorHorizontally {
            mirrorHorizontally = shouldMirror
            renderContent()
        }
        positionPanel(near: companionCenter, characterSize: characterSize, displayBounds: displayBounds)
    }

    func hide(animated: Bool = true) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        currentItem = nil
        guard panel.isVisible else { return }
        if !animated {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            self?.panel.orderOut(nil)
            self?.panel.alphaValue = 1
        })
    }

    private func renderContent() {
        guard let item = currentItem else { return }
        let bubbleImage = ThinkingCloudBubbleImageCache.shared.image(for: currentAsset)
        let view = ThinkingCloudBubbleView(
            item: item,
            asset: currentAsset,
            bubbleImage: bubbleImage,
            mirrorHorizontally: mirrorHorizontally,
            isChecked: isChecked,
            isPinned: isPinned,
            onToggleReminder: { [weak self] in
                guard let self, let current = self.currentItem else { return }
                self.isChecked.toggle()
                self.renderContent()
                self.onToggleReminder?(current)
                if self.isChecked {
                    self.dismissWorkItem?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        self?.hide(animated: true)
                    }
                    self.dismissWorkItem = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
                }
            },
            onPinToggle: item.kind == .reminder ? { [weak self] in
                guard let self, let current = self.currentItem else { return }
                self.onPinToggle?(current, self.panel.frame)
            } : nil,
            onDismiss: { [weak self] in
                guard let self else { return }
                if let current = self.currentItem {
                    self.onDismissRequested?(current)
                }
                self.hide(animated: true)
            }
        )
        let size = displaySize
        if isPinned {
            let container = PinnedThinkingCloudDragContainer(frame: CGRect(origin: .zero, size: size))
            container.onDragMoved = { [weak self] newCenter in
                guard let self else { return }
                let origin = CGPoint(x: (newCenter.x - size.width * 0.5).rounded(),
                                     y: (newCenter.y - size.height * 0.5).rounded())
                self.panel.setFrameOrigin(origin)
                self.onDragMoved?(newCenter)
            }
            container.onDragEnded = { [weak self] finalCenter in
                self?.onDragEnded?(finalCenter)
            }
            let hosting = NSHostingView(rootView: view)
            hosting.frame = CGRect(origin: .zero, size: size)
            hosting.autoresizingMask = [.width, .height]
            container.addSubview(hosting)
            panel.setContentSize(size)
            panel.contentView = container
        } else {
            let hosting = NSHostingView(rootView: view)
            hosting.frame = CGRect(origin: .zero, size: size)
            panel.setContentSize(size)
            panel.contentView = hosting
        }
    }

    private func positionPanel(near center: CGPoint, characterSize: CGFloat, displayBounds: CGRect) {
        let size = currentAsset.defaultDisplaySize
        // Anchor directly above & slightly alongside the companion so the bubble tail points at its head
        let horizontalOffset = mirrorHorizontally ? -size.width * 0.62 : -size.width * 0.38
        let rawX = center.x + horizontalOffset
        let rawY = center.y + characterSize * 0.36
        let clampedX = max(displayBounds.minX + 6, min(displayBounds.maxX - size.width - 6, rawX))
        let clampedY = max(displayBounds.minY + 6, min(displayBounds.maxY - size.height - 6, rawY))
        let targetOrigin = CGPoint(x: clampedX.rounded(), y: clampedY.rounded())
        if panel.frame.origin != targetOrigin {
            panel.setFrameOrigin(targetOrigin)
        }
    }
}

private final class PinnedThinkingCloudDragContainer: NSView {
    var onDragMoved: ((CGPoint) -> Void)?
    var onDragEnded: ((CGPoint) -> Void)?

    private var dragStartMouse: CGPoint?
    private var dragStartCenter: CGPoint?

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        dragStartMouse = NSEvent.mouseLocation
        dragStartCenter = CGPoint(x: window.frame.midX, y: window.frame.midY)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startMouse = dragStartMouse, let startCenter = dragStartCenter else {
            super.mouseDragged(with: event)
            return
        }
        let nowMouse = NSEvent.mouseLocation
        let nextCenter = CGPoint(
            x: startCenter.x + (nowMouse.x - startMouse.x),
            y: startCenter.y + (nowMouse.y - startMouse.y)
        )
        onDragMoved?(nextCenter)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStartMouse != nil, let window else {
            super.mouseUp(with: event)
            return
        }
        dragStartMouse = nil
        dragStartCenter = nil
        onDragEnded?(CGPoint(x: window.frame.midX, y: window.frame.midY))
    }
}
