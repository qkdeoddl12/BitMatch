import CoreAudio
import Foundation

/// Stored under the persistent Core Audio UID, never a display name or a session's object ID.
struct DeviceProfile: Codable, Equatable {
    enum Mode: String, Codable { case follow, fixed, monitor }
    enum Depth: String, Codable {
        case track, smart, keep

        func preferred(source: Int?) -> Int {
            switch self {
            case .keep: return 0
            case .smart: return max(24, source ?? 0)
            case .track: return source ?? 24
            }
        }
    }
    enum Restore: Int, Codable { case off = 0, short = 10, normal = 30, long = 60 }

    var mode: Mode = .follow
    var fixedRate: Double?
    var depth: Depth = .smart
    var restore: Restore = .normal
    var rules: [String: String] = [:]

    static func initial(transport: UInt32?, legacyDepth: Bool?) -> Self {
        let mode: Mode
        switch transport {
        case nil, kAudioDeviceTransportTypeUnknown, kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeBluetooth,
             kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeAirPlay,
             kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort,
             kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate:
            mode = .monitor
        default: mode = .follow
        }
        return Self(mode: mode, depth: legacyDepth.map { $0 ? .track : .keep } ?? .smart)
    }

    func rule(for source: Source, legacy: [String: SourceRule]) -> SourceRule {
        rules[source.id].flatMap(SourceRule.init(storage:)) ?? legacy[source.id] ?? source.defaultRule
    }
}

/// A nil defaults store keeps tests and previews fully in memory.
struct ProfileLibrary {
    private static let key = "outputProfiles.v1"
    private let defaults: UserDefaults?
    private let legacyDepth: Bool?
    private var profiles: [String: Data]

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        legacyDepth = defaults?.object(forKey: "matchBitDepth") as? Bool
        profiles = defaults?.dictionary(forKey: Self.key) as? [String: Data] ?? [:]
    }

    func profile(uid: String?, transport: UInt32?) -> DeviceProfile {
        guard let uid, !uid.isEmpty else { return DeviceProfile(mode: .monitor) }
        if let data = profiles[uid], let stored = try? JSONDecoder().decode(DeviceProfile.self, from: data) {
            return stored
        }
        return DeviceProfile.initial(transport: transport, legacyDepth: legacyDepth)
    }

    mutating func save(_ profile: DeviceProfile, uid: String?) {
        guard let uid, !uid.isEmpty, let data = try? JSONEncoder().encode(profile) else { return }
        profiles[uid] = data
        defaults?.set(profiles, forKey: Self.key)
    }
}

struct OutputRequest: Equatable {
    let rate: Double
    let depth: Int
    let minimum: Int
    let fixed: Bool
}

/// A restore is allowed only for a confirmed change made by this process, on this output.
/// The original and the last written format are deliberately never persisted.
struct RestoreSession {
    typealias Format = AudioDevice.Format
    let device: AudioDeviceID
    let uid: String
    let original: Format
    var written: Format
    var delay: DeviceProfile.Restore
    var quietSince: TimeInterval?

    static func recording(_ prior: Self?, device: AudioDeviceID, uid: String,
                          before: Format, after: Format, delay: DeviceProfile.Restore) -> Self? {
        guard delay != .off, !uid.isEmpty, before.channels == after.channels else { return nil }
        let continuing = prior?.owns(device: device, uid: uid, current: before) == true
        let original = continuing ? prior?.original ?? before : before
        guard original != after else { return nil }
        return Self(device: device, uid: uid, original: original, written: after, delay: delay)
    }

    func owns(device: AudioDeviceID?, uid: String?, current: Format?) -> Bool {
        self.device == device && self.uid == uid && current == written
    }

    mutating func ready(at now: TimeInterval, silent: Bool) -> Bool {
        guard silent, delay != .off else {
            quietSince = nil
            return false
        }
        if quietSince == nil { quietSince = now }
        return now - (quietSince ?? now) >= Double(delay.rawValue)
    }
}
