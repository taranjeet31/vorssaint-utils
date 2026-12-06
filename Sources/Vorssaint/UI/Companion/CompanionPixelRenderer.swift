// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import Foundation
import QuartzCore

/// Native Core Animation pixel-art renderer.
/// Pre-rasterizes each rig node, expression eye variant, and pixel-grid accessory
/// into crisp nearest-neighbor `CGImage` sprites once per configuration, then updates
/// layer transforms inside `CATransaction` with zero per-frame decoding or allocation.
final class CompanionPixelRenderer: CompanionRenderer {
    let rootLayer = CALayer()

    private var pack: CharacterPack?
    private var configuredSize: CGFloat = 0
    private var configuredScale: CGFloat = 0
    private var configuredPaletteID: String?

    private var nodeLayers: [String: CALayer] = [:]
    private var nodePivots: [String: CGPoint] = [:]
    private var expressionImages: [String: CGImage] = [:]
    private var defaultEyesImage: CGImage?
    private var wearableRearLayer: CALayer?
    private var wearableFrontLayer: CALayer?
    private var wearableState: AudioWearableRenderState = .empty
    private var lastWearableKey: String?
    private var canvasSize: CGSize = CGSize(width: 128, height: 140)
    private var scaleToPoints: CGFloat = 1
    private var pixelGridSize: CGFloat = 4

    private static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "transform": NSNull(),
        "opacity": NSNull(), "hidden": NSNull(), "contents": NSNull(),
        "frame": NSNull(), "sublayers": NSNull(), "anchorPoint": NSNull(),
    ]

    init() {
        rootLayer.actions = Self.noActions
        rootLayer.magnificationFilter = .nearest
        rootLayer.minificationFilter = .nearest
    }

    func configure(pack: CharacterPack, size: CGFloat, backingScale: CGFloat, paletteID: String?) {
        let clampedScale = max(1, backingScale)
        if self.pack?.id == pack.id,
           configuredSize == size,
           configuredScale == clampedScale,
           configuredPaletteID == paletteID {
            return
        }
        self.pack = pack
        self.configuredSize = size
        self.configuredScale = clampedScale
        self.configuredPaletteID = paletteID

        let cw = CGFloat(pack.canvasSize.first ?? 128)
        let ch = CGFloat(pack.canvasSize.dropFirst().first ?? 140)
        canvasSize = CGSize(width: cw, height: ch)
        pixelGridSize = CGFloat(pack.pixelGridSize ?? 4)
        scaleToPoints = size / max(cw, ch)

        let paletteMap = pack.palettes?.first(where: { $0.id == paletteID })?.colorMap ?? [:]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        rootLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        nodeLayers.removeAll()
        nodePivots.removeAll()
        expressionImages.removeAll()
        defaultEyesImage = nil
        wearableRearLayer = nil
        wearableFrontLayer = nil
        lastWearableKey = nil

        let displayW = (cw * scaleToPoints).rounded()
        let displayH = (ch * scaleToPoints).rounded()
        rootLayer.bounds = CGRect(x: 0, y: 0, width: displayW, height: displayH)
        rootLayer.contentsScale = clampedScale

        let rasterScale = max(2, clampedScale * max(1, size / 64))
        buildRigLayer(pack.rig, parent: nil, rasterScale: rasterScale, paletteMap: paletteMap,
                      displaySize: CGSize(width: displayW, height: displayH))

        for prop in pack.props {
            let propLayer = CALayer()
            propLayer.actions = Self.noActions
            propLayer.magnificationFilter = .nearest
            propLayer.minificationFilter = .nearest
            propLayer.contentsScale = clampedScale
            propLayer.bounds = CGRect(x: 0, y: 0, width: displayW, height: displayH)
            let px = CGFloat(prop.pivot.first ?? (cw * 0.5)) / cw
            let py = 1.0 - (CGFloat(prop.pivot.dropFirst().first ?? (ch * 0.5)) / ch)
            propLayer.anchorPoint = CGPoint(x: px, y: py)
            propLayer.position = CGPoint(x: px * displayW, y: py * displayH)
            propLayer.opacity = 0
            if let z = prop.zIndex {
                propLayer.zPosition = CGFloat(z)
            } else {
                propLayer.zPosition = 20
            }
            if !prop.art.isEmpty {
                propLayer.contents = CompanionSVGFragmentRasterizer.rasterize(
                    art: prop.art,
                    canvasSize: canvasSize,
                    scale: rasterScale,
                    colorMap: paletteMap
                )
            }
            let parentLayer = nodeLayers[prop.attachTo] ?? nodeLayers["root"] ?? rootLayer
            parentLayer.addSublayer(propLayer)
            nodeLayers[prop.id] = propLayer
            nodePivots[prop.id] = CGPoint(x: px * displayW, y: py * displayH)
        }

        // Pre-rasterize expression eye variants
        defaultEyesImage = nodeLayers["eyes"]?.contents as! CGImage?
        for (exprName, exprDef) in pack.expressions {
            if let eyeArt = exprDef.eyeArt, !eyeArt.isEmpty,
               let img = CompanionSVGFragmentRasterizer.rasterize(
                art: eyeArt,
                canvasSize: canvasSize,
                scale: rasterScale,
                colorMap: paletteMap
               ) {
                expressionImages[exprName] = img
            }
        }

        // Attach shared wearable rear/front layers to the live body transform.
        let bodyParent = nodeLayers["body"] ?? nodeLayers["root"] ?? rootLayer
        let rear = CALayer()
        rear.actions = Self.noActions
        rear.magnificationFilter = .nearest
        rear.minificationFilter = .nearest
        rear.contentsScale = clampedScale
        rear.bounds = CGRect(x: 0, y: 0, width: displayW, height: displayH)
        rear.position = CGPoint(x: displayW * 0.5, y: displayH * 0.5)
        rear.zPosition = -1
        rear.isHidden = true
        bodyParent.addSublayer(rear)
        wearableRearLayer = rear

        let front = CALayer()
        front.actions = Self.noActions
        front.magnificationFilter = .nearest
        front.minificationFilter = .nearest
        front.contentsScale = clampedScale
        front.bounds = CGRect(x: 0, y: 0, width: displayW, height: displayH)
        front.position = CGPoint(x: displayW * 0.5, y: displayH * 0.5)
        front.zPosition = 10
        front.isHidden = true
        bodyParent.addSublayer(front)
        wearableFrontLayer = front

        refreshWearableLayers()
    }

    private func buildRigLayer(_ node: RigNode,
                               parent: CALayer?,
                               rasterScale: CGFloat,
                               paletteMap: [String: String],
                               displaySize: CGSize) {
        let layer = CALayer()
        layer.actions = Self.noActions
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        layer.contentsScale = configuredScale
        layer.bounds = CGRect(origin: .zero, size: displaySize)

        let px = CGFloat(node.pivot.first ?? (canvasSize.width * 0.5)) / canvasSize.width
        // SVG Y grows downward; Core Animation layer anchorPoint Y=0 is bottom on macOS non-flipped layers.
        let py = 1.0 - (CGFloat(node.pivot.dropFirst().first ?? (canvasSize.height * 0.5)) / canvasSize.height)
        layer.anchorPoint = CGPoint(x: px, y: py)
        layer.position = CGPoint(x: px * displaySize.width, y: py * displaySize.height)
        if let z = node.zIndex {
            layer.zPosition = CGFloat(z)
        }

        if !node.art.isEmpty {
            let image = CompanionSVGFragmentRasterizer.rasterize(
                art: node.art,
                canvasSize: canvasSize,
                scale: rasterScale,
                colorMap: paletteMap
            )
            if node.id == "body" {
                let artwork = CALayer()
                artwork.actions = Self.noActions
                artwork.magnificationFilter = .nearest
                artwork.minificationFilter = .nearest
                artwork.contentsScale = configuredScale
                artwork.bounds = CGRect(origin: .zero, size: displaySize)
                artwork.position = CGPoint(x: displaySize.width * 0.5, y: displaySize.height * 0.5)
                artwork.zPosition = 0
                artwork.contents = image
                layer.addSublayer(artwork)
            } else {
                layer.contents = image
            }
        }

        if let parent {
            parent.addSublayer(layer)
        } else {
            rootLayer.addSublayer(layer)
        }
        nodeLayers[node.id] = layer
        nodePivots[node.id] = layer.position

        for child in node.children {
            buildRigLayer(child, parent: layer, rasterScale: rasterScale, paletteMap: paletteMap, displaySize: displaySize)
        }
    }

    func apply(pose: [String: [Double]],
               expression: CompanionExpressionState,
               facing: CompanionFacingDirection,
               reducedMotion: Bool) {
        guard let pack else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        for (nodeID, layer) in nodeLayers {
            let tuple = pose[nodeID] ?? CompanionPoseMixer.neutralTuple(for: nodeID, pack: pack)
            guard tuple.count == 6 else { continue }

            var tx = CGFloat(tuple[0]) * scaleToPoints
            var ty = -CGFloat(tuple[1]) * scaleToPoints // +Y in SVG is down; +Y in AppKit CALayer is up
            var angle = -CGFloat(tuple[2]) * .pi / 180.0 // SVG clockwise -> CA counter-clockwise
            var sx = CGFloat(tuple[3])
            let sy = CGFloat(tuple[4])
            let opacity = Float(tuple[5])

            if nodeID == "root" && facing == .left {
                sx = -sx
            }

            if nodeID == "eyes" {
                let exprKey = expression.isBlinking ? CompanionExpression.blinking.rawValue : expression.expression.rawValue
                if let img = expressionImages[exprKey] {
                    layer.contents = img
                } else {
                    layer.contents = defaultEyesImage
                }
                if !reducedMotion {
                    let maxX = CGFloat(pack.capabilities.gazeLimits.maxX)
                    let maxY = CGFloat(pack.capabilities.gazeLimits.maxY)
                    let gazeStep = pixelGridSize * 0.5
                    let gx = ((expression.gaze.x * maxX) / gazeStep).rounded() * gazeStep
                    let gy = ((expression.gaze.y * maxY) / gazeStep).rounded() * gazeStep
                    tx += gx * scaleToPoints
                    ty -= gy * scaleToPoints
                }
            }

            if !reducedMotion, let tiltDeg = pack.expressions[expression.expression.rawValue]?.tiltDegrees, nodeID == "body" {
                angle += -CGFloat(tiltDeg) * .pi / 180.0
            }

            // Snap pixel-art translation to crisp sub-point pixel boundaries
            let snapUnit = max(0.5, (pixelGridSize * scaleToPoints) * 0.25)
            tx = (tx / snapUnit).rounded() * snapUnit
            ty = (ty / snapUnit).rounded() * snapUnit

            var transform = CATransform3DIdentity
            transform = CATransform3DTranslate(transform, tx, ty, 0)
            if angle != 0 {
                transform = CATransform3DRotate(transform, angle, 0, 0, 1)
            }
            if sx != 1 || sy != 1 {
                transform = CATransform3DScale(transform, sx, sy, 1)
            }
            layer.transform = transform
            layer.opacity = opacity
        }

        // Hide wearable visually when a conflicting head prop (e.g. detectiveHat, chefHat, nightcap) is active,
        // while preserving logical equipped state.
        let conflictingHeadProps = ["detectiveHat", "chefHat", "nightcap"]
        let hasConflictingProp = conflictingHeadProps.contains { propID in
            guard let tuple = pose[propID], tuple.count == 6 else { return false }
            return tuple[5] > 0.05
        }
        let shouldShow = wearableState.effectiveVisibleKind != .none && !hasConflictingProp
        wearableRearLayer?.isHidden = !shouldShow
        wearableFrontLayer?.isHidden = !shouldShow
    }

    func setWearableState(_ state: AudioWearableRenderState) {
        guard state != wearableState else { return }
        wearableState = state
        refreshWearableLayers()
    }

    private func refreshWearableLayers() {
        guard let pack, let rear = wearableRearLayer, let front = wearableFrontLayer else { return }
        let kind = wearableState.effectiveVisibleKind
        guard kind != .none else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rear.isHidden = true
            front.isHidden = true
            rear.contents = nil
            front.contents = nil
            lastWearableKey = nil
            CATransaction.commit()
            return
        }

        let key = "\(pack.id)|\(kind.rawValue)|\(wearableState.phase.rawValue)|\(wearableState.frameIndex)|\(wearableState.palette.primaryHex)|\(Int(configuredSize))|\(Int(configuredScale))"
        guard key != lastWearableKey else { return }
        lastWearableKey = key

        let catalog = AudioWearableAssetCatalog.shared
        guard let slot = catalog.slotAssets(characterID: pack.id, form: "single", kind: kind) else { return }

        let tintMap = wearableState.palette.roleColorMap
        let pixelScale = max(2, configuredScale * max(1, configuredSize / 64))
        let smoothScale = kind == .wiredEarphones ? max(4, configuredScale * max(2, configuredSize / 32)) : pixelScale

        var rearImage: CGImage?
        var frontImage: CGImage?

        switch wearableState.phase {
        case .none:
            break
        case .wearing:
            if let rearURL = catalog.resolveURL(relativePath: slot.rear) {
                rearImage = CompanionSVGFragmentRasterizer.rasterizeSVGFile(
                    at: rearURL,
                    canvasSize: canvasSize,
                    scale: pixelScale,
                    tintRoleColors: tintMap
                )
            }
            if let frontURL = catalog.resolveURL(relativePath: slot.front) {
                frontImage = CompanionSVGFragmentRasterizer.rasterizeSVGFile(
                    at: frontURL,
                    canvasSize: canvasSize,
                    scale: smoothScale,
                    tintRoleColors: tintMap
                )
            }
        case .connecting, .disconnecting:
            let frames = wearableState.phase == .connecting ? slot.connectFrames : slot.disconnectFrames
            let idx = max(0, min(frames.count - 1, wearableState.frameIndex))
            if let frameURL = catalog.resolveURL(relativePath: frames[idx]),
               let svg = try? String(contentsOf: frameURL, encoding: .utf8) {
                if let rearFragment = CompanionSVGFragmentRasterizer.extractGroup(id: "audio-wearable-rear", from: svg) {
                    rearImage = CompanionSVGFragmentRasterizer.rasterize(
                        art: rearFragment,
                        canvasSize: canvasSize,
                        scale: pixelScale,
                        colorMap: [:],
                        tintRoleColors: tintMap
                    )
                }
                if let frontFragment = CompanionSVGFragmentRasterizer.extractGroup(id: "audio-wearable-front", from: svg) {
                    frontImage = CompanionSVGFragmentRasterizer.rasterize(
                        art: frontFragment,
                        canvasSize: canvasSize,
                        scale: smoothScale,
                        colorMap: [:],
                        tintRoleColors: tintMap
                    )
                }
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        front.magnificationFilter = kind == .wiredEarphones ? .trilinear : .nearest
        front.minificationFilter = kind == .wiredEarphones ? .trilinear : .nearest
        rear.contents = rearImage
        front.contents = frontImage
        rear.isHidden = false
        front.isHidden = false
        CATransaction.commit()
    }

    func reset() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (_, layer) in nodeLayers {
            layer.transform = CATransform3DIdentity
        }
        CATransaction.commit()
    }
}

// MARK: - Lightweight SVG Fragment Rasterizer

enum CompanionSVGFragmentRasterizer {
    static func rasterize(art: String,
                          canvasSize: CGSize,
                          scale: CGFloat,
                          colorMap: [String: String],
                          tintRoleColors: [String: String] = [:]) -> CGImage? {
        rasterize(art: art,
                  canvasSize: canvasSize,
                  scale: scale,
                  colorMap: colorMap,
                  tintRoleColors: tintRoleColors,
                  strippingGroupIDs: [])
    }

    static func extractGroup(id groupID: String, from svg: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: groupID)
        let pattern = "<g\\b[^>]*\\bid=\"\(escaped)\"[^>]*>.*?</g>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = svg as NSString
        guard let match = regex.firstMatch(in: svg, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return ns.substring(with: match.range)
    }

    private static let tokenTagRegex = try? NSRegularExpression(
        pattern: "<(g|rect|path|ellipse|circle)\\s+([^>]*)/?>|</(g)>",
        options: []
    )
    private static let attrRegex = try? NSRegularExpression(pattern: "([a-zA-Z-]+)=\"([^\"]*)\"", options: [])
    private static let pathTokenRegex = try? NSRegularExpression(pattern: "[a-zA-Z]|[-+]?(?:\\d+\\.?\\d*|\\.\\d+)", options: [])
    private static let viewBoxRegex = try? NSRegularExpression(pattern: "viewBox=\"\\s*([0-9.+-]+)\\s+([0-9.+-]+)\\s+([0-9.+-]+)\\s+([0-9.+-]+)\\s*\"", options: [])

    static func rasterizeSVGFile(at url: URL,
                                 canvasSize: CGSize,
                                 scale: CGFloat,
                                 colorMap: [String: String] = [:],
                                 tintRoleColors: [String: String] = [:],
                                 strippingGroupIDs: Set<String> = []) -> CGImage? {
        guard let svgString = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let effectiveCanvas = parseViewBoxSize(from: svgString) ?? canvasSize
        let scaleAdjust = max(1, canvasSize.width / max(1, effectiveCanvas.width))
        return rasterize(art: svgString,
                         canvasSize: effectiveCanvas,
                         scale: scale * scaleAdjust,
                         colorMap: colorMap,
                         tintRoleColors: tintRoleColors,
                         strippingGroupIDs: strippingGroupIDs)
    }

    private static func parseViewBoxSize(from svg: String) -> CGSize? {
        guard let regex = viewBoxRegex else { return nil }
        let ns = svg as NSString
        guard let match = regex.firstMatch(in: svg, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 5,
              let w = Double(ns.substring(with: match.range(at: 3))),
              let h = Double(ns.substring(with: match.range(at: 4))),
              w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    static func rasterize(art: String,
                          canvasSize: CGSize,
                          scale: CGFloat,
                          colorMap: [String: String],
                          tintRoleColors: [String: String] = [:],
                          strippingGroupIDs: Set<String>) -> CGImage? {
        let filteredArt = strippingGroupIDs.isEmpty ? art : stripGroups(strippingGroupIDs, from: art)
        let width = max(1, Int((canvasSize.width * scale).rounded()))
        let height = max(1, Int((canvasSize.height * scale).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.setShouldAntialias(false)
        ctx.setAllowsAntialiasing(false)
        ctx.interpolationQuality = .none
        // Flip to SVG top-down coordinate system
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)

        let elements = parseElements(from: filteredArt)
        for element in elements {
            draw(element, in: ctx, colorMap: colorMap, tintRoleColors: tintRoleColors)
        }
        return ctx.makeImage()
    }

    private static func stripGroups(_ groupIDs: Set<String>, from svg: String) -> String {
        var result = svg
        for groupID in groupIDs {
            let escaped = NSRegularExpression.escapedPattern(for: groupID)
            let pattern = "<g\\b[^>]*\\bid=\"\(escaped)\"[^>]*>.*?</g>"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) {
                let ns = result as NSString
                result = regex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }
        return result
    }

    private struct SVGElement {
        let tag: String
        let attrs: [String: String]
        let isAntialiased: Bool
        let groupOpacity: Double
    }

    private static func parseElements(from art: String) -> [SVGElement] {
        var result: [SVGElement] = []
        guard let tokenTagRegex, let attrRegex else { return result }
        let ns = art as NSString
        var groupStack: [(antialiased: Bool, opacity: Double)] = []
        let matches = tokenTagRegex.matches(in: art, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            if match.range(at: 3).location != NSNotFound {
                if !groupStack.isEmpty { groupStack.removeLast() }
                continue
            }
            let tag = ns.substring(with: match.range(at: 1))
            let attrString = ns.substring(with: match.range(at: 2))
            let fullMatch = ns.substring(with: match.range)
            let attrNS = attrString as NSString
            var attrs: [String: String] = [:]
            for am in attrRegex.matches(in: attrString, range: NSRange(location: 0, length: attrNS.length)) {
                attrs[attrNS.substring(with: am.range(at: 1))] = attrNS.substring(with: am.range(at: 2))
            }

            let parentAA = groupStack.last?.antialiased ?? false
            let parentOpacity = groupStack.last?.opacity ?? 1.0
            let localAA = (attrs["shape-rendering"] == "geometricPrecision") || parentAA
            let localOpacity = parentOpacity * (Double(attrs["opacity"] ?? "1") ?? 1.0)

            if tag == "g" {
                if !fullMatch.hasSuffix("/>") {
                    groupStack.append((antialiased: localAA, opacity: localOpacity))
                }
                continue
            }
            result.append(SVGElement(tag: tag, attrs: attrs, isAntialiased: localAA, groupOpacity: localOpacity))
        }
        return result
    }

    private static func draw(_ element: SVGElement,
                             in ctx: CGContext,
                             colorMap: [String: String],
                             tintRoleColors: [String: String]) {
        let rawFill = element.attrs["fill"] ?? "#000000"
        let fillHex = element.attrs["data-tint-fill"].flatMap { tintRoleColors[$0] } ?? rawFill
        let rawStroke = element.attrs["stroke"]
        let strokeHex = element.attrs["data-tint-stroke"].flatMap { tintRoleColors[$0] } ?? rawStroke
        let strokeWidth = Double(element.attrs["stroke-width"] ?? "1") ?? 1.0
        let elemOpacity = (Double(element.attrs["opacity"] ?? "1") ?? 1.0) * element.groupOpacity
        let fillOpacity = elemOpacity * (Double(element.attrs["fill-opacity"] ?? "1") ?? 1.0)
        let strokeOpacity = elemOpacity * (Double(element.attrs["stroke-opacity"] ?? "1") ?? 1.0)

        let path = CGMutablePath()
        switch element.tag {
        case "rect":
            let x = Double(element.attrs["x"] ?? "0") ?? 0
            let y = Double(element.attrs["y"] ?? "0") ?? 0
            let w = Double(element.attrs["width"] ?? "0") ?? 0
            let h = Double(element.attrs["height"] ?? "0") ?? 0
            let rx = Double(element.attrs["rx"] ?? "0") ?? 0
            if rx > 0 {
                path.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: rx, cornerHeight: rx)
            } else {
                path.addRect(CGRect(x: x, y: y, width: w, height: h))
            }
        case "ellipse":
            let cx = Double(element.attrs["cx"] ?? "0") ?? 0
            let cy = Double(element.attrs["cy"] ?? "0") ?? 0
            let rx = Double(element.attrs["rx"] ?? "0") ?? 0
            let ry = Double(element.attrs["ry"] ?? "0") ?? 0
            path.addEllipse(in: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
        case "circle":
            let cx = Double(element.attrs["cx"] ?? "0") ?? 0
            let cy = Double(element.attrs["cy"] ?? "0") ?? 0
            let r = Double(element.attrs["r"] ?? "0") ?? 0
            path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        case "path":
            if let d = element.attrs["d"] {
                appendSVGPath(d, to: path)
            }
        default:
            return
        }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        if element.isAntialiased {
            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)
        }

        if fillHex != "none", let fillColor = parseHexColor(fillHex, colorMap: colorMap, alphaMultiplier: fillOpacity) {
            ctx.addPath(path)
            ctx.setFillColor(fillColor)
            ctx.fillPath()
        }
        if let strokeHex, strokeHex != "none",
           let strokeColor = parseHexColor(strokeHex, colorMap: colorMap, alphaMultiplier: strokeOpacity) {
            ctx.addPath(path)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(CGFloat(strokeWidth))
            switch element.attrs["stroke-linecap"] {
            case "round": ctx.setLineCap(.round)
            case "butt": ctx.setLineCap(.butt)
            default: ctx.setLineCap(.square)
            }
            switch element.attrs["stroke-linejoin"] {
            case "round": ctx.setLineJoin(.round)
            case "bevel": ctx.setLineJoin(.bevel)
            default: ctx.setLineJoin(.miter)
            }
            ctx.strokePath()
        }
    }

    private static func parseHexColor(_ raw: String, colorMap: [String: String], alphaMultiplier: Double = 1.0) -> CGColor? {
        let mapped = colorMap[raw.lowercased()] ?? colorMap[raw] ?? raw
        var hex = mapped.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else { return nil }
        let clampedAlpha = max(0.0, min(1.0, alphaMultiplier))
        if hex.count == 6 {
            let r = CGFloat((value >> 16) & 0xFF) / 255.0
            let g = CGFloat((value >> 8) & 0xFF) / 255.0
            let b = CGFloat(value & 0xFF) / 255.0
            return CGColor(srgbRed: r, green: g, blue: b, alpha: CGFloat(clampedAlpha))
        } else {
            let r = CGFloat((value >> 24) & 0xFF) / 255.0
            let g = CGFloat((value >> 16) & 0xFF) / 255.0
            let b = CGFloat((value >> 8) & 0xFF) / 255.0
            let a = (CGFloat(value & 0xFF) / 255.0) * CGFloat(clampedAlpha)
            return CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
    }

    private static func appendSVGPath(_ d: String, to path: CGMutablePath) {
        // Tokenize SVG path commands and numbers
        guard let regex = pathTokenRegex else { return }
        let ns = d as NSString
        let tokens = regex.matches(in: d, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range)
        }

        var idx = 0
        var cur = CGPoint.zero
        var start = CGPoint.zero
        var cmd: Character = "M"

        func nextDouble() -> Double? {
            guard idx < tokens.count, let v = Double(tokens[idx]) else { return nil }
            idx += 1
            return v
        }

        while idx < tokens.count {
            let tok = tokens[idx]
            if tok.count == 1, let ch = tok.first, ch.isLetter {
                cmd = ch
                idx += 1
                if cmd == "Z" || cmd == "z" {
                    path.closeSubpath()
                    cur = start
                }
                continue
            }

            switch cmd {
            case "M":
                guard let x = nextDouble(), let y = nextDouble() else { return }
                cur = CGPoint(x: x, y: y)
                start = cur
                path.move(to: cur)
                cmd = "L"
            case "m":
                guard let dx = nextDouble(), let dy = nextDouble() else { return }
                cur = CGPoint(x: cur.x + CGFloat(dx), y: cur.y + CGFloat(dy))
                start = cur
                path.move(to: cur)
                cmd = "l"
            case "L":
                guard let x = nextDouble(), let y = nextDouble() else { return }
                cur = CGPoint(x: x, y: y)
                path.addLine(to: cur)
            case "l":
                guard let dx = nextDouble(), let dy = nextDouble() else { return }
                cur = CGPoint(x: cur.x + CGFloat(dx), y: cur.y + CGFloat(dy))
                path.addLine(to: cur)
            case "H":
                guard let x = nextDouble() else { return }
                cur = CGPoint(x: x, y: Double(cur.y))
                path.addLine(to: cur)
            case "h":
                guard let dx = nextDouble() else { return }
                cur = CGPoint(x: cur.x + CGFloat(dx), y: cur.y)
                path.addLine(to: cur)
            case "V":
                guard let y = nextDouble() else { return }
                cur = CGPoint(x: Double(cur.x), y: y)
                path.addLine(to: cur)
            case "v":
                guard let dy = nextDouble() else { return }
                cur = CGPoint(x: cur.x, y: cur.y + CGFloat(dy))
                path.addLine(to: cur)
            case "Q":
                guard let cx = nextDouble(), let cy = nextDouble(), let x = nextDouble(), let y = nextDouble() else { return }
                cur = CGPoint(x: x, y: y)
                path.addQuadCurve(to: cur, control: CGPoint(x: cx, y: cy))
            case "q":
                guard let dcx = nextDouble(), let dcy = nextDouble(), let dx = nextDouble(), let dy = nextDouble() else { return }
                let ctrl = CGPoint(x: cur.x + CGFloat(dcx), y: cur.y + CGFloat(dcy))
                cur = CGPoint(x: cur.x + CGFloat(dx), y: cur.y + CGFloat(dy))
                path.addQuadCurve(to: cur, control: ctrl)
            case "C":
                guard let c1x = nextDouble(), let c1y = nextDouble(),
                      let c2x = nextDouble(), let c2y = nextDouble(),
                      let x = nextDouble(), let y = nextDouble() else { return }
                cur = CGPoint(x: x, y: y)
                path.addCurve(to: cur, control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case "c":
                guard let dc1x = nextDouble(), let dc1y = nextDouble(),
                      let dc2x = nextDouble(), let dc2y = nextDouble(),
                      let dx = nextDouble(), let dy = nextDouble() else { return }
                let c1 = CGPoint(x: cur.x + CGFloat(dc1x), y: cur.y + CGFloat(dc1y))
                let c2 = CGPoint(x: cur.x + CGFloat(dc2x), y: cur.y + CGFloat(dc2y))
                cur = CGPoint(x: cur.x + CGFloat(dx), y: cur.y + CGFloat(dy))
                path.addCurve(to: cur, control1: c1, control2: c2)
            default:
                idx += 1
            }
        }
    }
}
