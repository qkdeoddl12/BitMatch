import CoreAudio
import Foundation

/// Thin Core Audio wrapper for reading and changing an output device's sample rate and bit depth.
enum AudioDevice {
    private static let standardRates: [Double] = [
        44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000, 705600, 768000,
    ]

    static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, initial: T) -> T? {
        var addr = addr
        var result = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        return status == noErr ? result : nil
    }

    private static func array<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, of: T.Type) -> [T] {
        var addr = addr
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr,
              size > 0, Int(size).isMultiple(of: MemoryLayout<T>.stride) else { return [] }
        let capacity = Int(size) / MemoryLayout<T>.stride
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: capacity)
        defer { pointer.deallocate() }
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, pointer) == noErr else { return [] }
        return Array(UnsafeBufferPointer(start: pointer, count: min(capacity, Int(size) / MemoryLayout<T>.stride)))
    }

    private static func set<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, _ newValue: T) -> Bool {
        var addr = addr
        return withUnsafePointer(to: newValue) {
            AudioObjectSetPropertyData(object, &addr, 0, nil, UInt32(MemoryLayout<T>.size), $0) == noErr
        }
    }

    // MARK: Reading

    static func defaultOutputID() -> AudioDeviceID? {
        let id = value(AudioObjectID(kAudioObjectSystemObject),
                       address(kAudioHardwarePropertyDefaultOutputDevice),
                       initial: AudioDeviceID(kAudioObjectUnknown))
        return id == kAudioObjectUnknown ? nil : id
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var text: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &text) {
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, $0)
        }
        guard status == noErr, let text else { return nil }
        return text.takeRetainedValue() as String
    }

    static func name(_ device: AudioDeviceID) -> String? {
        string(device, kAudioObjectPropertyName)?.trimmingCharacters(in: .whitespaces)
    }

    static func uid(_ device: AudioDeviceID) -> String? {
        guard let id = string(device, kAudioDevicePropertyDeviceUID), !id.isEmpty else { return nil }
        return id
    }

    /// A failed query must not be interpreted as permission to interrupt another app.
    static func isIdle(_ device: AudioDeviceID) -> Bool {
        value(device, address(kAudioDevicePropertyDeviceIsRunningSomewhere), initial: UInt32(1)) == 0
    }

    static func nominalRate(_ device: AudioDeviceID) -> Double? {
        guard let rate = value(device, address(kAudioDevicePropertyNominalSampleRate), initial: Float64(0)),
              rate.isFinite, rate > 0 else { return nil }
        return rate
    }

    static func availableRates(_ device: AudioDeviceID) -> [Double] {
        let ranges = array(device, address(kAudioDevicePropertyAvailableNominalSampleRates), of: AudioValueRange.self)
        var rates = Set<Double>()
        for range in ranges {
            if range.mMinimum == range.mMaximum {
                rates.insert(range.mMinimum)
            } else {
                standardRates.filter { range.mMinimum <= $0 && $0 <= range.mMaximum }.forEach { rates.insert($0) }
            }
        }
        return rates.filter { $0.isFinite && (8000...768000).contains($0) }.sorted()
    }

    static func outputStream(_ device: AudioDeviceID) -> AudioStreamID? {
        array(device, address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput),
              of: AudioStreamID.self).first
    }

    static func physicalFormat(_ stream: AudioStreamID) -> AudioStreamBasicDescription? {
        value(stream, address(kAudioStreamPropertyPhysicalFormat), initial: AudioStreamBasicDescription())
    }

    struct Format: Equatable {
        let rate: Double
        let bits: Int
        let channels: UInt32

        func confirmed(nominal: Double?, physical: Format?) -> Bool {
            nominal == rate && physical == self
        }
    }

    static func outputFormat(_ device: AudioDeviceID) -> Format? {
        guard let stream = outputStream(device), let format = physicalFormat(stream),
              format.mFormatID == kAudioFormatLinearPCM, format.mSampleRate.isFinite, format.mSampleRate > 0,
              format.mBitsPerChannel > 0, format.mChannelsPerFrame > 0 else { return nil }
        return Format(rate: format.mSampleRate, bits: Int(format.mBitsPerChannel), channels: format.mChannelsPerFrame)
    }

    // MARK: Switching

    /// The device rate that suits a track best:
    /// exact match > integer multiple (44.1 -> 88.2) > lowest rate above > highest available.
    static func bestRate(for target: Double, among rates: [Double]) -> Double? {
        guard target.isFinite, target > 0 else { return nil }
        let rates = rates.filter { $0.isFinite && $0 > 0 }.sorted()
        if rates.contains(target) { return target }
        if let multiple = rates.first(where: { $0 > target && $0.truncatingRemainder(dividingBy: target) == 0 }) {
            return multiple
        }
        return rates.first(where: { $0 > target }) ?? rates.last
    }

    struct ApplyResult {
        /// The sample rate the device should end up at.
        let target: Format
        /// True if the device accepted a format change and is now moving to `target`.
        let changing: Bool
    }

    /// Choose the least padding that meets the preference. A 16-bit-only DAC can still
    /// play a CD in Smart mode, but must never be selected as a substitute for a 24-bit source.
    static func chooseDepth(preferred: Int, minimum: Int, current: Int, supported: [Int]) -> Int? {
        let usable = supported.filter { $0 > 0 && $0 >= minimum }
        if preferred == 0 { return usable.contains(current) ? current : nil }
        return usable.filter { $0 >= preferred }.min() ?? usable.max()
    }

    /// Resolve the complete physical format before any hardware write. This is also used
    /// by the compatibility tests and by the read-only device inspection command.
    static func plan(_ request: OutputRequest, rates: [Double], current: AudioStreamBasicDescription,
                     formats: [AudioStreamRangedDescription]) -> AudioStreamBasicDescription? {
        guard let rate = bestRate(for: request.rate, among: rates), !request.fixed || rate == request.rate,
              current.mFormatID == kAudioFormatLinearPCM, current.mBitsPerChannel > 0,
              current.mChannelsPerFrame > 0, current.mSampleRate.isFinite, current.mSampleRate > 0
        else { return nil }
        let pool = formats.filter {
            $0.mFormat.mFormatID == kAudioFormatLinearPCM &&
            $0.mFormat.mChannelsPerFrame == current.mChannelsPerFrame &&
            $0.mSampleRateRange.mMinimum <= rate && rate <= $0.mSampleRateRange.mMaximum
        }.map(\.mFormat)
        guard let bits = chooseDepth(preferred: request.depth, minimum: request.minimum,
                                     current: Int(current.mBitsPerChannel),
                                     supported: pool.map({ Int($0.mBitsPerChannel) })) else { return nil }
        let matches = pool.filter { $0.mBitsPerChannel == bits }
        guard var format = matches.first(where: { $0.mFormatFlags == current.mFormatFlags }) ?? matches.first
        else { return nil }
        format.mSampleRate = rate
        return format
    }

    private static func availableFormats(_ stream: AudioStreamID) -> [AudioStreamRangedDescription] {
        array(stream, address(kAudioStreamPropertyAvailablePhysicalFormats), of: AudioStreamRangedDescription.self)
    }

    static func apply(sampleRate wanted: Double, bitDepth: Int, minimum: Int,
                      to device: AudioDeviceID, uid expectedUID: String, fixed: Bool,
                      restoring session: RestoreSession? = nil, permission: () -> Bool) -> ApplyResult? {
        let request = OutputRequest(rate: wanted, depth: bitDepth, minimum: minimum, fixed: fixed)
        guard let stream = outputStream(device), let current = physicalFormat(stream),
              let format = plan(request, rates: availableRates(device), current: current,
                                formats: availableFormats(stream)) else { return nil }
        let target = Format(rate: format.mSampleRate, bits: Int(format.mBitsPerChannel),
                            channels: format.mChannelsPerFrame)
        let before = Format(rate: current.mSampleRate, bits: Int(current.mBitsPerChannel),
                            channels: current.mChannelsPerFrame)
        if let session {
            guard session.owns(device: device, uid: expectedUID, current: before),
                  session.written.rate == nominalRate(device), isIdle(device),
                  session.original == target else { return nil }
        }
        func stillSelected() -> Bool {
            permission() && device == defaultOutputID() && uid(device) == expectedUID && outputStream(device) == stream
        }
        var changing = false
        if before != target {
            // Never retry an unsupported physical change as a nominal-only request. That
            // can cause a driver to choose a different channel count or a lower depth.
            guard stillSelected(), outputFormat(device) == before,
                  set(stream, address(kAudioStreamPropertyPhysicalFormat), format) else { return nil }
            changing = true
        }
        // Drivers may settle asynchronously. Do not fight an in-flight format change.
        if nominalRate(device) != target.rate, stillSelected(), outputFormat(device) == target,
           set(device, address(kAudioDevicePropertyNominalSampleRate), target.rate) {
            changing = true
        }
        return ApplyResult(target: target, changing: changing)
    }

    /// Includes no user names, persistent device identifiers or playback metadata.
    static func inspectOutputs() {
        let ids = array(AudioObjectID(kAudioObjectSystemObject), address(kAudioHardwarePropertyDevices),
                        of: AudioObjectID.self)
        for (index, id) in ids.enumerated() {
            guard let stream = outputStream(id), let current = physicalFormat(stream) else { continue }
            let rates = availableRates(id)
            let formats = availableFormats(stream)
            let transport = value(id, address(kAudioDevicePropertyTransportType), initial: UInt32(0))
            let initial = DeviceProfile.initial(transport: transport, legacyDepth: nil)
            let supported = rates.compactMap { rate -> String? in
                let request = OutputRequest(rate: rate, depth: 24, minimum: 16, fixed: true)
                guard let target = plan(request, rates: rates, current: current, formats: formats) else { return nil }
                return "\(rateNumber(rate))/\(target.mBitsPerChannel)"
            }
            print("Output \(index + 1)\(defaultOutputID() == id ? " (default)" : "") • \(initial.mode.rawValue) by default")
            print("  \(formatRate(current.mSampleRate)) · \(current.mBitsPerChannel)-bit · \(current.mChannelsPerFrame) ch")
            print("  Advertised Smart targets (kHz/bit, 16-bit source): \(supported.joined(separator: " "))")
        }
    }

    // MARK: Who is playing

    struct OutputProcess {
        var bundleID: String
        var pid: pid_t
    }

    struct Activity {
        var outputs: [OutputProcess] = []
        var hasInput = false
        var unavailable = false

        var protection: WorkProtection? {
            if unavailable { return .unavailable }
            if hasInput { return .input }
            return outputs.compactMap { WorkProtection.reason(bundle: $0.bundleID) }.first
        }
    }

    /// Query running flags only. An input can use a different device from the selected output.
    static func activity(on device: AudioDeviceID?) -> Activity {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let list = array(system, address(kAudioHardwarePropertyProcessObjectList), of: AudioObjectID.self)
        var result = Activity(unavailable: list.isEmpty)
        for process in list {
            if !result.hasInput {
                result.hasInput = value(process, address(kAudioProcessPropertyIsRunningInput), initial: UInt32(0)) == 1
            }
            guard value(process, address(kAudioProcessPropertyIsRunningOutput), initial: UInt32(0)) == 1
            else { continue }
            if let device {
                let used = array(process, address(kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput),
                                 of: AudioObjectID.self)
                if !used.isEmpty, !used.contains(device) { continue }
            }
            let bundle = string(process, kAudioProcessPropertyBundleID) ?? ""
            let pid = value(process, address(kAudioProcessPropertyPID), initial: pid_t(0)) ?? 0
            result.outputs.append(OutputProcess(bundleID: bundle, pid: pid))
        }
        return result
    }

    // MARK: Snapshot

    /// Everything the UI shows about the default output device, read in one go.
    struct Snapshot {
        var id: AudioDeviceID
        var name: String?
        var rate: Double?
        var bits: Int?
        var rates: [Double]
        var physicalRate: Double? = nil
        var uid: String? = nil
        var transport: UInt32? = nil
        // Filled by DeviceController for a specific request, including hardware padding.
        var expected: Format? = nil
        var channels: UInt32? = nil
    }

    static func snapshot() -> Snapshot? {
        guard let id = defaultOutputID() else { return nil }
        let format = outputFormat(id)
        return Snapshot(id: id, name: name(id), rate: nominalRate(id), bits: format?.bits,
                        rates: availableRates(id), physicalRate: format?.rate, uid: uid(id),
                        transport: value(id, address(kAudioDevicePropertyTransportType), initial: UInt32(0)),
                        channels: format?.channels)
    }
}
