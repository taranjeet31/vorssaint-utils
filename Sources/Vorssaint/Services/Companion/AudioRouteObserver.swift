// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation
import IOBluetooth

// MARK: - Device Metadata & Snapshots

enum AudioRouteTransport: String, Codable, Equatable, Sendable {
    case builtIn
    case usb
    case bluetooth
    case airPlay
    case displayAudio
    case virtual
    case other
    case unknown

    init(coreAudioTransport: UInt32?) {
        guard let coreAudioTransport else {
            self = .unknown
            return
        }
        switch coreAudioTransport {
        case kAudioDeviceTransportTypeBuiltIn:
            self = .builtIn
        case kAudioDeviceTransportTypeUSB:
            self = .usb
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            self = .bluetooth
        case kAudioDeviceTransportTypeAirPlay:
            self = .airPlay
        case kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI:
            self = .displayAudio
        case kAudioDeviceTransportTypeVirtual,
             kAudioDeviceTransportTypeAggregate,
             kAudioDeviceTransportTypeAutoAggregate:
            self = .virtual
        default:
            self = .other
        }
    }
}

struct AudioRouteDeviceMetadata: Equatable, Sendable {
    let id: String
    let name: String
    let transport: AudioRouteTransport
    let dataSourceName: String?
    let terminalTypes: [UInt32]
    let bluetoothMajorClass: UInt32?
    let bluetoothMinorClass: UInt32?
    let isConnectedOnly: Bool

    init(id: String,
         name: String,
         transport: AudioRouteTransport = .unknown,
         dataSourceName: String? = nil,
         terminalTypes: [UInt32] = [],
         bluetoothMajorClass: UInt32? = nil,
         bluetoothMinorClass: UInt32? = nil,
         isConnectedOnly: Bool = false) {
        self.id = id
        self.name = name
        self.transport = transport
        self.dataSourceName = dataSourceName
        self.terminalTypes = terminalTypes
        self.bluetoothMajorClass = bluetoothMajorClass
        self.bluetoothMinorClass = bluetoothMinorClass
        self.isConnectedOnly = isConnectedOnly
    }
}

struct AudioRouteSnapshot: Equatable, Sendable {
    let activeOutput: AudioRouteDeviceMetadata?
    let connectedDevices: [AudioRouteDeviceMetadata]

    static let empty = AudioRouteSnapshot(activeOutput: nil, connectedDevices: [])
}

// MARK: - Classification & Resolution

enum AudioWearableClassificationCategory: String, Equatable, Sendable {
    case wearable
    case nonWearable
    case unknown
}

enum AudioWearableSubtype: String, Equatable, Sendable {
    case headphones
    case wiredEarphones
    case unknown
}

struct AudioWearableClassification: Equatable, Sendable {
    let category: AudioWearableClassificationCategory
    let subtype: AudioWearableSubtype

    static let nonWearable = AudioWearableClassification(category: .nonWearable, subtype: .unknown)
    static let unknown = AudioWearableClassification(category: .unknown, subtype: .unknown)
}

enum AudioWearableDeviceClassifier {
    private static let nonWearableTerms: [String] = [
        "speaker", "speakers", "soundbar", "homepod", "sonos", "echo", "bose soundlink",
        "jbl flip", "jbl charge", "jbl pulse", "jbl boombox", "jbl clip", "jbl go",
        "ue boom", "megaboom", "marshall", "display audio", "monitor", "hdmi",
        "displayport", "apple tv", "airplay", "carplay", "car audio", "dock",
        "built-in output", "macbook", "imac", "mac mini", "mac studio", "mac pro"
    ]

    private static let inEarTerms: [String] = [
        "airpods pro", "airpods", "earpods", "earbud", "earbuds", "earphone", "earphones",
        "in-ear", "in ear", "iem", "galaxy buds", "pixel buds", "nothing ear",
        "sony wf", "wf-", "powerbeats", "beats fit", "beats flex", "beatsx",
        "studio buds", "soundcore liberty", "jabra elite", "quietcomfort earbuds"
    ]

    private static let overEarTerms: [String] = [
        "airpods max", "headphone", "headphones", "headset", "over-ear", "over ear",
        "on-ear", "on ear", "sony wh", "wh-", "quietcomfort", "bose qc",
        "beats solo", "beats studio", "momentum", "px7", "px8", "bathys", "hd 6", "hd 8"
    ]

    static func classify(_ device: AudioRouteDeviceMetadata) -> AudioWearableClassification {
        // Virtual, AirPlay, and Display Audio (HDMI/DP) are never personal wearables.
        switch device.transport {
        case .virtual, .airPlay, .displayAudio:
            return .nonWearable
        case .builtIn, .usb, .bluetooth, .other, .unknown:
            break
        }

        let normalized = normalizeText([device.name, device.id, device.dataSourceName ?? ""].joined(separator: " "))

        // Explicit non-wearable Bluetooth minor classes (loudspeaker, portable audio, car, TV, hi-fi)
        if let major = device.bluetoothMajorClass, major == 0x04, let minor = device.bluetoothMinorClass {
            if [0x05, 0x07, 0x08, 0x0A, 0x0E, 0x0F].contains(minor) {
                return .nonWearable
            }
        }

        // Explicit speaker terminal types override ambiguous names unless a headphone terminal is also present.
        let hasHeadphoneTerminal = device.terminalTypes.contains(kAudioStreamTerminalTypeHeadphones)
        let hasSpeakerTerminal = device.terminalTypes.contains {
            $0 == kAudioStreamTerminalTypeSpeaker
                || $0 == kAudioStreamTerminalTypeLFESpeaker
                || $0 == kAudioStreamTerminalTypeReceiverSpeaker
        }
        if hasSpeakerTerminal && !hasHeadphoneTerminal {
            return .nonWearable
        }

        // Built-in Mac speakers / internal output are non-wearable.
        if device.transport == .builtIn {
            let isBuiltInHeadphones = hasHeadphoneTerminal
                || normalized.contains("headphone")
                || normalized.contains("headset")
                || normalized.contains("earphone")
            if !isBuiltInHeadphones {
                return .nonWearable
            }
        }

        // Check strong non-wearable name terms (unless terminal explicitly says headphones).
        if !hasHeadphoneTerminal, nonWearableTerms.contains(where: { normalized.contains($0) }) {
            return .nonWearable
        }

        // Determine if wearable is confirmed via hardware metadata or strong model/type terms.
        let isWearableBluetoothClass: Bool = {
            guard let major = device.bluetoothMajorClass, major == 0x04,
                  let minor = device.bluetoothMinorClass else { return false }
            return [0x01, 0x02, 0x06].contains(minor)
        }()

        let matchesInEar = inEarTerms.contains { normalized.contains($0) } && !normalized.contains("airpods max")
        let matchesOverEar = overEarTerms.contains { normalized.contains($0) }

        let confirmedWearable = hasHeadphoneTerminal
            || isWearableBluetoothClass
            || matchesInEar
            || matchesOverEar

        guard confirmedWearable else {
            return .unknown
        }

        // Determine subtype (AirPods Max takes precedence over generic "airpods").
        if normalized.contains("airpods max") {
            return AudioWearableClassification(category: .wearable, subtype: .headphones)
        }
        if matchesInEar && !normalized.contains("headphone") && !normalized.contains("headset") {
            return AudioWearableClassification(category: .wearable, subtype: .wiredEarphones)
        }
        if matchesOverEar {
            return AudioWearableClassification(category: .wearable, subtype: .headphones)
        }
        // Confirmed wearable with unknown subtype -> default to headphones.
        return AudioWearableClassification(category: .wearable, subtype: .headphones)
    }
}

enum AudioWearableResolver {
    static func resolveDesiredKind(snapshot: AudioRouteSnapshot,
                                   preferences: AudioAccessoryPreferences,
                                   characterSupportsAccessories: Bool = true,
                                   randomizedChoice: AudioWearableKind? = nil) -> AudioWearableKind {
        guard preferences.enabled, characterSupportsAccessories else {
            return .none
        }

        let targetDevice: AudioRouteDeviceMetadata?
        switch preferences.source {
        case .activeOutput:
            if let active = snapshot.activeOutput,
               AudioWearableDeviceClassifier.classify(active).category == .wearable {
                targetDevice = active
            } else {
                targetDevice = nil
            }
        case .connectedDevice:
            if let active = snapshot.activeOutput,
               AudioWearableDeviceClassifier.classify(active).category == .wearable {
                targetDevice = active
            } else {
                // Deterministic selection: first confirmed wearable in snapshot order.
                targetDevice = snapshot.connectedDevices.first {
                    AudioWearableDeviceClassifier.classify($0).category == .wearable
                }
            }
        }

        guard let device = targetDevice else {
            return .none
        }

        switch preferences.appearance {
        case .headphones:
            return .headphones
        case .wiredEarphones:
            return .wiredEarphones
        case .automatic:
            let classification = AudioWearableDeviceClassifier.classify(device)
            switch classification.subtype {
            case .wiredEarphones:
                return .wiredEarphones
            case .headphones, .unknown:
                return .headphones
            }
        case .randomized:
            if let randomizedChoice, randomizedChoice != .none {
                return randomizedChoice
            }
            let classification = AudioWearableDeviceClassifier.classify(device)
            return classification.subtype == .wiredEarphones ? .wiredEarphones : .headphones
        }
    }
}

private func normalizeText(_ raw: String) -> String {
    raw.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        .lowercased()
        .replacingOccurrences(of: #"[^a-z0-9-]+"#, with: " ", options: .regularExpression)
}

// MARK: - Route Observer Protocol & Core Audio Implementation

protocol AudioRouteObserving: AnyObject {
    var currentSnapshot: AudioRouteSnapshot { get }
    func start(onChange: @escaping (AudioRouteSnapshot) -> Void)
    func stop()
    func refreshNow()
}

/// Observational-only Core Audio + optional Bluetooth connected-device observer.
/// Never modifies system audio output, never requests microphone permissions,
/// and never blocks the main thread on Bluetooth queries.
final class CoreAudioRouteObserver: AudioRouteObserving {
    private(set) var currentSnapshot: AudioRouteSnapshot = .empty
    private var onChange: ((AudioRouteSnapshot) -> Void)?
    private var isStarted = false

    private var observedDefaultDeviceID: AudioObjectID = kAudioObjectUnknown
    private var bluetoothQueue = DispatchQueue(label: "com.vorssaint.audio-wearable.bt", qos: .utility)
    private var cachedConnectedBluetooth: [AudioRouteDeviceMetadata] = []
    private var btMonitor: NotchAccessoryConnectionMonitor?

    private static let systemSelectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioHardwarePropertyDevices,
    ]

    deinit {
        stop()
    }

    func start(onChange: @escaping (AudioRouteSnapshot) -> Void) {
        stop()
        self.onChange = onChange
        isStarted = true

        for selector in Self.systemSelectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListener(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                Self.systemListenerCallback,
                Unmanaged.passUnretained(self).toOpaque()
            )
        }

        let monitor = NotchAccessoryConnectionMonitor()
        self.btMonitor = monitor
        monitor.start { [weak self] _ in
            self?.refreshBluetoothSnapshotAsync()
        }

        refreshBluetoothSnapshotAsync()
        refreshNow()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        onChange = nil
        btMonitor?.stop()
        btMonitor = nil
        uninstallDataSourceListener()

        for selector in Self.systemSelectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListener(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                Self.systemListenerCallback,
                Unmanaged.passUnretained(self).toOpaque()
            )
        }
    }

    func refreshNow() {
        guard isStarted else { return }
        let defaultID = Self.readDefaultOutputDeviceID()
        if defaultID != observedDefaultDeviceID {
            uninstallDataSourceListener()
            installDataSourceListener(for: defaultID)
        }

        let active = defaultID != kAudioObjectUnknown ? Self.readDeviceMetadata(deviceID: defaultID) : nil
        let snapshot = AudioRouteSnapshot(activeOutput: active, connectedDevices: cachedConnectedBluetooth)
        if snapshot != currentSnapshot {
            currentSnapshot = snapshot
            onChange?(snapshot)
        }
    }

    private func refreshBluetoothSnapshotAsync() {
        bluetoothQueue.async { [weak self] in
            let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            var connected: [AudioRouteDeviceMetadata] = []
            for device in paired {
                guard device.isConnected() else { continue }
                let major = UInt32(device.deviceClassMajor)
                let minor = UInt32(device.deviceClassMinor)
                guard major == 0x04 else { continue }
                let name = device.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let addr = device.addressString ?? name
                guard !addr.isEmpty else { continue }
                connected.append(AudioRouteDeviceMetadata(
                    id: addr,
                    name: name.isEmpty ? addr : name,
                    transport: .bluetooth,
                    dataSourceName: nil,
                    terminalTypes: [],
                    bluetoothMajorClass: major,
                    bluetoothMinorClass: minor,
                    isConnectedOnly: true
                ))
            }
            connected.sort { $0.id < $1.id }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isStarted else { return }
                self.cachedConnectedBluetooth = connected
                self.refreshNow()
            }
        }
    }

    private func installDataSourceListener(for deviceID: AudioObjectID) {
        guard deviceID != kAudioObjectUnknown else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return }
        if AudioObjectAddPropertyListener(
            deviceID,
            &addr,
            Self.deviceListenerCallback,
            Unmanaged.passUnretained(self).toOpaque()
        ) == noErr {
            observedDefaultDeviceID = deviceID
        }
    }

    private func uninstallDataSourceListener() {
        guard observedDefaultDeviceID != kAudioObjectUnknown else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListener(
            observedDefaultDeviceID,
            &addr,
            Self.deviceListenerCallback,
            Unmanaged.passUnretained(self).toOpaque()
        )
        observedDefaultDeviceID = kAudioObjectUnknown
    }

    private static let systemListenerCallback: AudioObjectPropertyListenerProc = { _, _, _, clientData in
        guard let clientData else { return noErr }
        let observer = Unmanaged<CoreAudioRouteObserver>.fromOpaque(clientData).takeUnretainedValue()
        DispatchQueue.main.async {
            observer.refreshNow()
        }
        return noErr
    }

    private static let deviceListenerCallback: AudioObjectPropertyListenerProc = { _, _, _, clientData in
        guard let clientData else { return noErr }
        let observer = Unmanaged<CoreAudioRouteObserver>.fromOpaque(clientData).takeUnretainedValue()
        DispatchQueue.main.async {
            observer.refreshNow()
        }
        return noErr
    }

    // MARK: - Core Audio Metadata Helpers

    private static func readDefaultOutputDeviceID() -> AudioObjectID {
        var deviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : kAudioObjectUnknown
    }

    private static func readDeviceMetadata(deviceID: AudioObjectID) -> AudioRouteDeviceMetadata? {
        let uid = readCFString(deviceID: deviceID, selector: kAudioDevicePropertyDeviceUID) ?? "\(deviceID)"
        let name = readCFString(deviceID: deviceID, selector: kAudioObjectPropertyName) ?? uid
        let transportRaw = readUInt32(deviceID: deviceID, selector: kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal)
        let dataSourceName = readDataSourceName(deviceID: deviceID)
        let terminalTypes = readOutputTerminalTypes(deviceID: deviceID)
        return AudioRouteDeviceMetadata(
            id: uid,
            name: name,
            transport: AudioRouteTransport(coreAudioTransport: transportRaw),
            dataSourceName: dataSourceName,
            terminalTypes: terminalTypes
        )
    }

    private static func readCFString(deviceID: AudioObjectID,
                                     selector: AudioObjectPropertySelector,
                                     scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &cfStr)
        guard status == noErr, let str = cfStr?.takeRetainedValue() as String? else { return nil }
        return str
    }

    private static func readUInt32(deviceID: AudioObjectID,
                                   selector: AudioObjectPropertySelector,
                                   scope: AudioObjectPropertyScope) -> UInt32? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    private static func readDataSourceName(deviceID: AudioObjectID) -> String? {
        guard var sourceID = readUInt32(deviceID: deviceID, selector: kAudioDevicePropertyDataSource, scope: kAudioObjectPropertyScopeOutput) else {
            return nil
        }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSourceNameForIDCFString,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return nil }
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
        let status: OSStatus = withUnsafeMutablePointer(to: &sourceID) { srcPtr in
            withUnsafeMutablePointer(to: &cfName) { namePtr in
                var translation = AudioValueTranslation(
                    mInputData: srcPtr,
                    mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                    mOutputData: namePtr,
                    mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
                )
                return AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &translation)
            }
        }
        guard status == noErr, let name = cfName?.takeRetainedValue() as String? else { return nil }
        return name
    }

    private static func readOutputTerminalTypes(deviceID: AudioObjectID) -> [UInt32] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioStreamID>.size
        var streams = [AudioStreamID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &streams) == noErr else {
            return []
        }
        var terminals: [UInt32] = []
        for streamID in streams {
            if let term = readUInt32(deviceID: streamID, selector: kAudioStreamPropertyTerminalType, scope: kAudioObjectPropertyScopeGlobal) {
                terminals.append(term)
            }
        }
        return terminals
    }
}
