// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import QuartzCore

/// Shared thread-safe texture cache for frame-based character packs so switching
/// between Island, Desktop, and Settings Preview reuses pre-rasterized `CGImage`s.
private final class CompanionFrameTextureCache {
    static let shared = CompanionFrameTextureCache()
    private let lock = NSLock()
    private var cache: [String: (image: CGImage, contentBounds: CGRect)] = [:]
    private var order: [String] = []
    private let maxEntries = 400

    func get(key: String) -> (image: CGImage, contentBounds: CGRect)? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func set(key: String, image: CGImage, contentBounds: CGRect) {
        lock.lock()
        if cache[key] == nil {
            order.append(key)
            while order.count > maxEntries {
                let evicted = order.removeFirst()
                cache.removeValue(forKey: evicted)
            }
        }
        cache[key] = (image, contentBounds)
        lock.unlock()
    }
}

/// Native Core Animation renderer for frame-based pixel-art characters (e.g. Baymax, Batman).
/// Pre-warms SVG frames into cached nearest-neighbor `CGImage` textures in the background
/// and updates layer contents inside `CATransaction` only when the frame/transform actually changes.
final class CompanionFrameRenderer: CompanionRenderer {
    let rootLayer = CALayer()
    private let spriteLayer = CALayer()

    private var pack: CharacterPack?
    private var configuredSize: CGFloat = 0
    private var configuredScale: CGFloat = 0
    private var configuredPaletteID: String?
    private var canvasSize: CGSize = CGSize(width: 64, height: 64)
    private var displaySize: CGSize = CGSize(width: 64, height: 64)
    private var rasterScale: CGFloat = 2

    var stripIllustrativeProps: Bool = true
    /// When true (e.g. inside the Dynamic Island), `.face` mode zooms to the tight
    /// head bounding box so the character's face fills the Island track cleanly.
    var fitFaceTightly: Bool = false

    private var activePresentationState: CompanionPresentationState = .body
    private var activeClipID: String = "idle"
    private var activeFrameIndex: Int = 0
    private var wearableState: AudioWearableRenderState = .empty

    // Dirty-checking state to eliminate redundant CATransaction work when holding frames
    private var lastAppliedKey: String?
    private var lastAppliedTransformKey: String?

    private static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "transform": NSNull(),
        "opacity": NSNull(), "hidden": NSNull(), "contents": NSNull(),
        "frame": NSNull(), "sublayers": NSNull(), "anchorPoint": NSNull(),
    ]

    init() {
        rootLayer.actions = Self.noActions
        rootLayer.magnificationFilter = .nearest
        rootLayer.minificationFilter = .nearest

        spriteLayer.actions = Self.noActions
        spriteLayer.magnificationFilter = .nearest
        spriteLayer.minificationFilter = .nearest
        rootLayer.addSublayer(spriteLayer)
    }

    func configure(pack: CharacterPack, size: CGFloat, backingScale: CGFloat, paletteID: String?) {
        let clampedScale = max(1, backingScale)
        if self.pack?.id == pack.id,
           configuredSize == size,
           configuredScale == clampedScale,
           configuredPaletteID == paletteID {
            return
        }

        let packOrScaleChanged = self.pack?.id != pack.id
            || configuredPaletteID != paletteID
            || abs(configuredScale - clampedScale) > 0.01
            || abs(configuredSize - size) > 8

        self.pack = pack
        self.configuredSize = size
        self.configuredScale = clampedScale
        self.configuredPaletteID = paletteID
        self.lastAppliedKey = nil
        self.lastAppliedTransformKey = nil

        let cw = CGFloat(pack.canvasSize.first ?? 64)
        let ch = CGFloat(pack.canvasSize.dropFirst().first ?? 64)
        canvasSize = CGSize(width: cw, height: ch)

        let rawScale = size / max(cw, ch)
        let displayW = max(1, (cw * rawScale).rounded())
        let displayH = max(1, (ch * rawScale).rounded())
        displaySize = CGSize(width: displayW, height: displayH)
        let targetRasterScale = max(2, (clampedScale * max(1, size / 64)).rounded(.up))
        rasterScale = targetRasterScale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        rootLayer.bounds = CGRect(x: 0, y: 0, width: displayW, height: displayH)
        rootLayer.contentsScale = clampedScale
        spriteLayer.bounds = CGRect(x: 0, y: 0, width: displayW, height: displayH)
        spriteLayer.position = CGPoint(x: displayW * 0.5, y: displayH * 0.5)
        spriteLayer.contentsScale = clampedScale

        if packOrScaleChanged {
            prewarmTexturesInBackground(pack: pack, rasterScale: targetRasterScale, paletteID: paletteID)
        }
    }

    func setFrameState(presentationState: CompanionPresentationState,
                       clipID: String,
                       frameIndex: Int) {
        self.activePresentationState = presentationState
        self.activeClipID = clipID
        self.activeFrameIndex = frameIndex
    }

    func setWearableState(_ state: AudioWearableRenderState) {
        self.wearableState = state
    }

    func apply(pose: [String: [Double]],
               expression: CompanionExpressionState,
               facing: CompanionFacingDirection,
               reducedMotion: Bool) {
        guard let pack else { return }

        let wearableResolution = AudioWearableAssetCatalog.shared.frameAssetPath(
            characterID: pack.id,
            presentationState: activePresentationState,
            clipID: activeClipID,
            frameIndex: activeFrameIndex,
            wearable: wearableState
        )
        let usesWearableAsset = wearableResolution != nil
        let relativePath = wearableResolution?.path ?? resolveFramePath(pack: pack, expression: expression)
        let strippedGroups: Set<String> = stripIllustrativeProps ? ["ledge-reference", "grapple-line"] : []
        let tintRoles = usesWearableAsset ? wearableState.palette.roleColorMap : [:]
        let effectiveScale = (usesWearableAsset && wearableState.effectiveVisibleKind == .wiredEarphones)
            ? max(4, rasterScale * 2)
            : rasterScale
        let wearableTag = usesWearableAsset ? "\(wearableState.effectiveVisibleKind.rawValue)|\(wearableState.palette.primaryHex)" : ""
        let cacheKey = cacheKeyFor(packID: pack.id, relativePath: relativePath, rasterScale: effectiveScale,
                                   paletteID: configuredPaletteID, wearableTag: wearableTag, stripping: strippedGroups)

        let maxGazePx = activePresentationState == .face
            ? max(1.5, (configuredSize / 14.0).rounded())
            : 0
        let tx = (expression.gaze.x * maxGazePx).rounded()
        let ty = (-expression.gaze.y * maxGazePx).rounded()

        let transformKey = "\(activePresentationState.rawValue)|\(fitFaceTightly)|\(facing.rawValue)|\(Int(tx))|\(Int(ty))"
        if cacheKey == lastAppliedKey && transformKey == lastAppliedTransformKey {
            return
        }

        let entry = cachedEntry(relativePath: relativePath, cacheKey: cacheKey, pack: pack,
                                rasterScale: effectiveScale, paletteID: configuredPaletteID,
                                usesWearableCatalog: usesWearableAsset,
                                tintRoleColors: tintRoles,
                                stripping: strippedGroups)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if cacheKey != lastAppliedKey, let entry {
            spriteLayer.contents = entry.image
            lastAppliedKey = cacheKey
        }

        if transformKey != lastAppliedTransformKey || cacheKey != lastAppliedKey {
            lastAppliedTransformKey = transformKey
            var faceScale: CGFloat = 1.0
            var centerOffset = CGPoint.zero
            if activePresentationState == .face, fitFaceTightly, let entry,
               entry.contentBounds.width > 0.05, entry.contentBounds.height > 0.05 {
                let maxDim = max(entry.contentBounds.width, entry.contentBounds.height)
                faceScale = min(2.2, 0.90 / maxDim)
                let midX = entry.contentBounds.midX - 0.5
                let midY = 0.5 - entry.contentBounds.midY
                centerOffset = CGPoint(
                    x: (-midX * displaySize.width * faceScale).rounded(),
                    y: (-midY * displaySize.height * faceScale).rounded()
                )
            }

            let flip: CGFloat = facing == .left ? -1 : 1
            var t = CATransform3DIdentity
            t = CATransform3DTranslate(t, tx + centerOffset.x, ty + centerOffset.y, 0)
            t = CATransform3DScale(t, flip * faceScale, faceScale, 1)
            spriteLayer.transform = t
        }
    }

    func reset() {
        activePresentationState = .face
        activeClipID = "idle"
        activeFrameIndex = 0
        lastAppliedKey = nil
        lastAppliedTransformKey = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        spriteLayer.transform = CATransform3DIdentity
        CATransaction.commit()
    }

    // MARK: - Frame & Asset Resolution

    private func resolveFramePath(pack: CharacterPack, expression: CompanionExpressionState) -> String {
        switch activePresentationState {
        case .face:
            if expression.isBlinking, let blinkPath = pack.expressionAssetPath(for: .blinking) {
                return blinkPath
            }
            if expression.expression != .neutral, let exprPath = pack.expressionAssetPath(for: expression.expression) {
                return exprPath
            }
            if configuredSize <= 36, let smallModel = pack.models?["island-32"] {
                return smallModel
            }
            return pack.presentation?.faceAsset
                ?? pack.models?["island"]
                ?? pack.expressionAssetPath(for: .neutral)
                ?? ""

        case .expanding, .collapsing:
            if let clip = pack.frameClip(activeClipID), !clip.frames.isEmpty {
                let idx = max(0, min(clip.frames.count - 1, activeFrameIndex))
                return clip.frames[idx].file
            }
            return pack.presentation?.faceAsset ?? ""

        case .body:
            if let clip = pack.frameClip(activeClipID), !clip.frames.isEmpty {
                let idx = max(0, min(clip.frames.count - 1, activeFrameIndex))
                return clip.frames[idx].file
            }
            if let idle = pack.frameClip("idle"), !idle.frames.isEmpty {
                let idx = max(0, min(idle.frames.count - 1, activeFrameIndex))
                return idle.frames[idx].file
            }
            return pack.presentation?.bodyAsset ?? pack.models?["desktop"] ?? ""
        }
    }

    private func cacheKeyFor(packID: String,
                             relativePath: String,
                             rasterScale: CGFloat,
                             paletteID: String?,
                             wearableTag: String = "",
                             stripping: Set<String>) -> String {
        let stripKey = stripping.isEmpty ? "" : stripping.sorted().joined(separator: ",")
        return "\(packID)|\(relativePath)|\(Int(rasterScale))|\(paletteID ?? "")|\(wearableTag)|\(stripKey)"
    }

    private func cachedEntry(relativePath: String,
                             cacheKey: String,
                             pack: CharacterPack,
                             rasterScale: CGFloat,
                             paletteID: String?,
                             usesWearableCatalog: Bool = false,
                             tintRoleColors: [String: String] = [:],
                             stripping: Set<String>) -> (image: CGImage, contentBounds: CGRect)? {
        if let cached = CompanionFrameTextureCache.shared.get(key: cacheKey) {
            return cached
        }
        let resolvedURL: URL? = usesWearableCatalog
            ? AudioWearableAssetCatalog.shared.resolveURL(relativePath: relativePath)
            : pack.resolveAssetURL(relativePath: relativePath)
        guard !relativePath.isEmpty, let url = resolvedURL else {
            return nil
        }
        let paletteMap = pack.palettes?.first(where: { $0.id == paletteID })?.colorMap ?? [:]
        guard let cg = CompanionSVGFragmentRasterizer.rasterizeSVGFile(
            at: url,
            canvasSize: canvasSize,
            scale: rasterScale,
            colorMap: paletteMap,
            tintRoleColors: tintRoleColors,
            strippingGroupIDs: stripping
        ) else {
            return nil
        }
        let bounds = Self.normalizedOpaqueBounds(in: cg)
        CompanionFrameTextureCache.shared.set(key: cacheKey, image: cg, contentBounds: bounds)
        return (cg, bounds)
    }

    private func prewarmTexturesInBackground(pack: CharacterPack, rasterScale: CGFloat, paletteID: String?) {
        let canvas = canvasSize
        let stripping: Set<String> = stripIllustrativeProps ? ["ledge-reference", "grapple-line"] : []
        var paths: [String] = []
        if let models = pack.models { paths.append(contentsOf: models.values) }
        if let exprs = pack.expressionAssets { paths.append(contentsOf: exprs.values) }
        if let clips = pack.frameClips {
            for clip in clips.values {
                for frame in clip.frames {
                    paths.append(frame.file)
                }
            }
        }
        let uniquePaths = Array(Set(paths))
        let paletteMap = pack.palettes?.first(where: { $0.id == paletteID })?.colorMap ?? [:]

        DispatchQueue.global(qos: .userInitiated).async {
            for relPath in uniquePaths {
                let stripKey = stripping.isEmpty ? "" : stripping.sorted().joined(separator: ",")
                let key = "\(pack.id)|\(relPath)|\(Int(rasterScale))|\(paletteID ?? "")|\(stripKey)"
                if CompanionFrameTextureCache.shared.get(key: key) != nil { continue }
                guard let url = pack.resolveAssetURL(relativePath: relPath),
                      let cg = CompanionSVGFragmentRasterizer.rasterizeSVGFile(
                        at: url,
                        canvasSize: canvas,
                        scale: rasterScale,
                        colorMap: paletteMap,
                        strippingGroupIDs: stripping
                      ) else { continue }
                let bounds = Self.normalizedOpaqueBounds(in: cg)
                CompanionFrameTextureCache.shared.set(key: key, image: cg, contentBounds: bounds)
            }
        }
    }

    private static func normalizedOpaqueBounds(in image: CGImage) -> CGRect {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0, let data = image.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let bpp = max(4, image.bitsPerPixel / 8)
        let bpr = image.bytesPerRow
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h {
            let row = ptr + y * bpr
            for x in 0..<w {
                if row[x * bpp + 3] > 10 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        return CGRect(
            x: CGFloat(minX) / CGFloat(w),
            y: CGFloat(minY) / CGFloat(h),
            width: CGFloat(maxX - minX + 1) / CGFloat(w),
            height: CGFloat(maxY - minY + 1) / CGFloat(h)
        )
    }
}
