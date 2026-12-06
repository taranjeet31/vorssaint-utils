// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

// MARK: - Domain Types

enum AudioWearableKind: String, Codable, CaseIterable, Equatable, Sendable {
    case none
    case headphones
    case wiredEarphones

    var isEquipped: Bool { self != .none }
}

enum AudioAccessoryAppearance: String, Codable, CaseIterable, Equatable, Sendable {
    case automatic
    case headphones
    case wiredEarphones
    case randomized
}

enum AudioAccessorySwitchFrequency: String, Codable, CaseIterable, Equatable, Sendable {
    case rare
    case normal
    case frequent
    case custom

    func intervalRangeSeconds(customMin: TimeInterval, customMax: TimeInterval) -> ClosedRange<TimeInterval> {
        switch self {
        case .rare: return 360...720
        case .normal: return 180...480
        case .frequent: return 90...240
        case .custom:
            let low = max(15, min(7200, customMin.isFinite ? customMin : 180))
            let high = max(low, min(7200, customMax.isFinite ? customMax : 480))
            return low...high
        }
    }
}

enum AudioAccessoryColorMode: String, Codable, CaseIterable, Equatable, Sendable {
    case characterDefault
    case custom
}

enum AudioAccessorySource: String, Codable, CaseIterable, Equatable, Sendable {
    case activeOutput
    case connectedDevice
}

enum AudioAccessoryTintRole: String, Codable, CaseIterable, Equatable, Sendable {
    case primary
    case contrast
    case detail
}

struct AudioAccessoryStyle: Codable, Equatable, Sendable {
    var colorMode: AudioAccessoryColorMode = .characterDefault
    var customColorHex: String? = nil

    static let `default` = AudioAccessoryStyle()
}

struct AudioAccessoryPreferences: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var appearance: AudioAccessoryAppearance = .automatic
    var source: AudioAccessorySource = .activeOutput
    var switchFrequency: AudioAccessorySwitchFrequency = .normal
    var customSwitchMinSeconds: TimeInterval = 180
    var customSwitchMaxSeconds: TimeInterval = 480
    var stylesByCharacterID: [String: AudioAccessoryStyle] = [:]

    func style(for characterID: String) -> AudioAccessoryStyle {
        stylesByCharacterID[characterID] ?? .default
    }

    mutating func setStyle(_ style: AudioAccessoryStyle, for characterID: String) {
        if style == .default {
            stylesByCharacterID.removeValue(forKey: characterID)
        } else {
            var sanitized = style
            if let hex = sanitized.customColorHex {
                sanitized.customColorHex = AudioAccessoryPaletteResolver.normalizeHex(hex)
            }
            if sanitized.colorMode == .custom && sanitized.customColorHex == nil {
                sanitized.colorMode = .characterDefault
            }
            stylesByCharacterID[characterID] = sanitized
        }
    }

    mutating func resetStyle(for characterID: String) {
        stylesByCharacterID.removeValue(forKey: characterID)
    }

    static func load(from defaults: UserDefaults = .standard) -> AudioAccessoryPreferences {
        let enabled = defaults.object(forKey: DefaultsKey.notchMascotAudioWearablesEnabled) as? Bool ?? true
        let appearance = AudioAccessoryAppearance(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotAudioWearablesAppearance) ?? ""
        ) ?? .automatic
        let source = AudioAccessorySource(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotAudioWearablesSource) ?? ""
        ) ?? .activeOutput
        let switchFrequency = AudioAccessorySwitchFrequency(
            rawValue: defaults.string(forKey: DefaultsKey.notchMascotAudioWearablesSwitchFrequency) ?? ""
        ) ?? .normal
        let rawMin = defaults.object(forKey: DefaultsKey.notchMascotAudioWearablesCustomSwitchMinSeconds) as? Double ?? 180
        let rawMax = defaults.object(forKey: DefaultsKey.notchMascotAudioWearablesCustomSwitchMaxSeconds) as? Double ?? 480
        let safeMin = max(15, min(7200, rawMin.isFinite ? rawMin : 180))
        let safeMax = max(safeMin, min(7200, rawMax.isFinite ? rawMax : 480))
        var styles: [String: AudioAccessoryStyle] = [:]
        if let data = defaults.data(forKey: DefaultsKey.notchMascotAudioWearablesStyles),
           let decoded = try? JSONDecoder().decode([String: AudioAccessoryStyle].self, from: data) {
            for (charID, style) in decoded {
                var clean = style
                clean.customColorHex = AudioAccessoryPaletteResolver.normalizeHex(style.customColorHex)
                if clean.colorMode == .custom && clean.customColorHex == nil {
                    clean.colorMode = .characterDefault
                }
                styles[charID] = clean
            }
        }
        return AudioAccessoryPreferences(
            enabled: enabled,
            appearance: appearance,
            source: source,
            switchFrequency: switchFrequency,
            customSwitchMinSeconds: safeMin,
            customSwitchMaxSeconds: safeMax,
            stylesByCharacterID: styles
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: DefaultsKey.notchMascotAudioWearablesEnabled)
        defaults.set(appearance.rawValue, forKey: DefaultsKey.notchMascotAudioWearablesAppearance)
        defaults.set(source.rawValue, forKey: DefaultsKey.notchMascotAudioWearablesSource)
        defaults.set(switchFrequency.rawValue, forKey: DefaultsKey.notchMascotAudioWearablesSwitchFrequency)
        defaults.set(customSwitchMinSeconds, forKey: DefaultsKey.notchMascotAudioWearablesCustomSwitchMinSeconds)
        defaults.set(customSwitchMaxSeconds, forKey: DefaultsKey.notchMascotAudioWearablesCustomSwitchMaxSeconds)
        if stylesByCharacterID.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.notchMascotAudioWearablesStyles)
        } else if let data = try? JSONEncoder().encode(stylesByCharacterID) {
            defaults.set(data, forKey: DefaultsKey.notchMascotAudioWearablesStyles)
        }
    }
}

// MARK: - Palette & Tinting

struct AudioAccessoryPalette: Equatable, Hashable, Sendable {
    let primaryHex: String
    let contrastHex: String
    let detailHex: String

    var roleColorMap: [String: String] {
        [
            AudioAccessoryTintRole.primary.rawValue: primaryHex,
            AudioAccessoryTintRole.contrast.rawValue: contrastHex,
            AudioAccessoryTintRole.detail.rawValue: detailHex,
        ]
    }

    var primaryCGColor: CGColor { Self.cgColor(fromHex: primaryHex) }
    var contrastCGColor: CGColor { Self.cgColor(fromHex: contrastHex) }
    var detailCGColor: CGColor { Self.cgColor(fromHex: detailHex) }

    static func cgColor(fromHex hex: String) -> CGColor {
        guard let rgb = AudioAccessoryPaletteResolver.rgbChannels(fromHex: hex) else {
            return CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
        return CGColor(
            srgbRed: CGFloat(rgb.0) / 255.0,
            green: CGFloat(rgb.1) / 255.0,
            blue: CGFloat(rgb.2) / 255.0,
            alpha: 1.0
        )
    }
}

enum AudioAccessoryPaletteResolver {
    static let defaultColorsByCharacterID: [String: String] = [
        "baymax": "#D92C2C",
        "batman": "#FFFFFF",
        "claude": "#7A4DFF",
        "default": "#000000",
        "vorssaint-mascot": "#000000",
    ]

    static let lightContrastHex = "#252830"
    static let darkContrastHex = "#E1E4E8"
    static let brightnessThreshold = 140.0

    static func defaultPrimaryHex(for characterID: String) -> String {
        defaultColorsByCharacterID[characterID.lowercased()] ?? "#000000"
    }

    /// Normalizes a 6-digit sRGB hex string (with or without leading `#`) to `#RRGGBB`.
    /// Rejects malformed strings, alpha-bearing 8-digit strings, or out-of-range values.
    static func normalizeHex(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            trimmed.removeFirst()
        }
        guard trimmed.count == 6 else { return nil }
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            let isHex = (v >= 48 && v <= 57) || (v >= 65 && v <= 70) || (v >= 97 && v <= 102)
            if !isHex { return nil }
        }
        return "#" + trimmed.uppercased()
    }

    static func rgbChannels(fromHex hex: String) -> (Int, Int, Int)? {
        guard let normalized = normalizeHex(hex) else { return nil }
        let hexDigits = String(normalized.dropFirst())
        guard let value = UInt32(hexDigits, radix: 16) else { return nil }
        let r = Int((value >> 16) & 0xFF)
        let g = Int((value >> 8) & 0xFF)
        let b = Int(value & 0xFF)
        return (r, g, b)
    }

    static func hexString(r: Int, g: Int, b: Int) -> String {
        let cr = max(0, min(255, r))
        let cg = max(0, min(255, g))
        let cb = max(0, min(255, b))
        return String(format: "#%02X%02X%02X", cr, cg, cb)
    }

    static func weightedBrightness(r: Int, g: Int, b: Int) -> Double {
        0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
    }

    static func resolvePalette(primaryHex rawHex: String) -> AudioAccessoryPalette {
        let normalized = normalizeHex(rawHex) ?? "#000000"
        guard let (r, g, b) = rgbChannels(fromHex: normalized) else {
            return AudioAccessoryPalette(primaryHex: "#000000", contrastHex: darkContrastHex, detailHex: "#3B3B3B")
        }
        let brightness = weightedBrightness(r: r, g: g, b: b)
        let isBright = brightness >= brightnessThreshold
        let contrastHex = isBright ? lightContrastHex : darkContrastHex
        let target = isBright ? 0.0 : 255.0
        let dr = max(0, min(255, Int((0.77 * Double(r) + 0.23 * target).rounded())))
        let dg = max(0, min(255, Int((0.77 * Double(g) + 0.23 * target).rounded())))
        let db = max(0, min(255, Int((0.77 * Double(b) + 0.23 * target).rounded())))
        let detailHex = hexString(r: dr, g: dg, b: db)
        return AudioAccessoryPalette(primaryHex: normalized, contrastHex: contrastHex, detailHex: detailHex)
    }

    static func resolvePalette(for characterID: String, style: AudioAccessoryStyle?) -> AudioAccessoryPalette {
        let defaultHex = defaultPrimaryHex(for: characterID)
        if let style, style.colorMode == .custom, let custom = normalizeHex(style.customColorHex) {
            return resolvePalette(primaryHex: custom)
        }
        return resolvePalette(primaryHex: defaultHex)
    }
}

// MARK: - Runtime Render State

enum AudioWearablePhase: String, Equatable, Sendable {
    case none
    case connecting
    case wearing
    case disconnecting
}

struct AudioWearableRenderState: Equatable, Sendable {
    var kind: AudioWearableKind = .none
    var phase: AudioWearablePhase = .none
    var frameIndex: Int = 0
    var palette: AudioAccessoryPalette = AudioAccessoryPaletteResolver.resolvePalette(primaryHex: "#000000")
    var isVisuallySuppressed: Bool = false

    static let empty = AudioWearableRenderState()

    var effectiveVisibleKind: AudioWearableKind {
        guard !isVisuallySuppressed, phase != .none else { return .none }
        return kind
    }

    var isTransitioning: Bool {
        phase == .connecting || phase == .disconnecting
    }
}
