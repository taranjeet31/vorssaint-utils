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
            layer.contents = CompanionSVGFragmentRasterizer.rasterize(
                art: node.art,
                canvasSize: canvasSize,
                scale: rasterScale,
                colorMap: paletteMap
            )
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
                          colorMap: [String: String]) -> CGImage? {
        rasterize(art: art, canvasSize: canvasSize, scale: scale, colorMap: colorMap, strippingGroupIDs: [])
    }

    private static let tagRegex = try? NSRegularExpression(pattern: "<(rect|path|ellipse|circle)\\s+([^>]*)/?>", options: [])
    private static let attrRegex = try? NSRegularExpression(pattern: "([a-zA-Z-]+)=\"([^\"]*)\"", options: [])
    private static let pathTokenRegex = try? NSRegularExpression(pattern: "[a-zA-Z]|[-+]?(?:\\d+\\.?\\d*|\\.\\d+)", options: [])
    private static let viewBoxRegex = try? NSRegularExpression(pattern: "viewBox=\"\\s*([0-9.+-]+)\\s+([0-9.+-]+)\\s+([0-9.+-]+)\\s+([0-9.+-]+)\\s*\"", options: [])

    static func rasterizeSVGFile(at url: URL,
                                 canvasSize: CGSize,
                                 scale: CGFloat,
                                 colorMap: [String: String] = [:],
                                 strippingGroupIDs: Set<String> = []) -> CGImage? {
        guard let svgString = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let effectiveCanvas = parseViewBoxSize(from: svgString) ?? canvasSize
        let scaleAdjust = max(1, canvasSize.width / max(1, effectiveCanvas.width))
        return rasterize(art: svgString,
                         canvasSize: effectiveCanvas,
                         scale: scale * scaleAdjust,
                         colorMap: colorMap,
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
            draw(element, in: ctx, colorMap: colorMap)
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
    }

    private static func parseElements(from art: String) -> [SVGElement] {
        var result: [SVGElement] = []
        guard let tagRegex, let attrRegex else { return result }
        let ns = art as NSString
        let matches = tagRegex.matches(in: art, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let tag = ns.substring(with: match.range(at: 1))
            let attrString = ns.substring(with: match.range(at: 2))
            let attrNS = attrString as NSString
            var attrs: [String: String] = [:]
            for am in attrRegex.matches(in: attrString, range: NSRange(location: 0, length: attrNS.length)) {
                attrs[attrNS.substring(with: am.range(at: 1))] = attrNS.substring(with: am.range(at: 2))
            }
            result.append(SVGElement(tag: tag, attrs: attrs))
        }
        return result
    }

    private static func draw(_ element: SVGElement, in ctx: CGContext, colorMap: [String: String]) {
        let fillHex = element.attrs["fill"] ?? "#000000"
        let strokeHex = element.attrs["stroke"]
        let strokeWidth = Double(element.attrs["stroke-width"] ?? "1") ?? 1.0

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

        if fillHex != "none", let fillColor = parseHexColor(fillHex, colorMap: colorMap) {
            ctx.addPath(path)
            ctx.setFillColor(fillColor)
            ctx.fillPath()
        }
        if let strokeHex, strokeHex != "none", let strokeColor = parseHexColor(strokeHex, colorMap: colorMap) {
            ctx.addPath(path)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(CGFloat(strokeWidth))
            ctx.setLineCap(.square)
            ctx.setLineJoin(.miter)
            ctx.strokePath()
        }
    }

    private static func parseHexColor(_ raw: String, colorMap: [String: String]) -> CGColor? {
        let mapped = colorMap[raw.lowercased()] ?? colorMap[raw] ?? raw
        var hex = mapped.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else { return nil }
        if hex.count == 6 {
            let r = CGFloat((value >> 16) & 0xFF) / 255.0
            let g = CGFloat((value >> 8) & 0xFF) / 255.0
            let b = CGFloat(value & 0xFF) / 255.0
            return CGColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        } else {
            let r = CGFloat((value >> 24) & 0xFF) / 255.0
            let g = CGFloat((value >> 16) & 0xFF) / 255.0
            let b = CGFloat((value >> 8) & 0xFF) / 255.0
            let a = CGFloat(value & 0xFF) / 255.0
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
            case "C":
                guard let c1x = nextDouble(), let c1y = nextDouble(),
                      let c2x = nextDouble(), let c2y = nextDouble(),
                      let x = nextDouble(), let y = nextDouble() else { return }
                cur = CGPoint(x: x, y: y)
                path.addCurve(to: cur, control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            default:
                idx += 1
            }
        }
    }
}
