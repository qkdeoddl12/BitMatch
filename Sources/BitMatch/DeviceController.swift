import CoreAudio
import Foundation
import os

/// Runs every Core Audio call on one background queue, so a slow or disappearing device
/// can never stall the menu bar.
final class DeviceController: @unchecked Sendable {
    /// Called on the main queue with the device's current state. `settled` is true when this
    /// is the outcome of the most recent `match` request.
    var onSnapshot: ((AudioDevice.Snapshot?, _ settled: Bool) -> Void)?
    /// Called on the main queue when the default output device changes.
    var onDefaultDeviceChange: (() -> Void)?
    /// Called on the main queue every couple of seconds with the apps that are playing audio.
    var onActivity: ((AudioDeviceID?, AudioDevice.Activity) -> Void)?
    var onRestore: ((String, Bool) -> Void)?

    /// How often to look at which apps are playing. Also the unit of the "is it still playing" debounce.
    private static let activityInterval: TimeInterval = 2

    /// How long to wait for a device to finish changing format before reporting what it did.
    private static let settleTimeout: TimeInterval = 2.5

    private let queue = DispatchQueue(label: "bitmatch.audio", qos: .userInitiated)
    private let latestRequest = OSAllocatedUnfairLock(initialState: 0)

    // Touched only on `queue`.
    private var watched = AudioDeviceID(kAudioObjectUnknown)
    private var rateListener: AudioObjectPropertyListenerBlock?
    private var watchedStream = AudioStreamID(kAudioObjectUnknown)
    private var activityTimer: DispatchSourceTimer?
    private var restore: RestoreSession?
    private var idleTicket: Int?
    private var protectWork = true

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: Self.activityInterval, leeway: .milliseconds(300))
        timer.setEventHandler { [weak self] in self?.reportActivity() }
        timer.resume()
        activityTimer = timer

        var addr = AudioDevice.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.onDefaultDeviceChange?()
        }
        refresh()
    }

    /// Looks at which apps are playing right away instead of waiting for the next tick.
    func pollActivityNow() {
        queue.async { [self] in reportActivity() }
    }

    private func reportActivity() {
        let device = AudioDevice.defaultOutputID()
        let activity = AudioDevice.activity(on: device)
        DispatchQueue.main.async { self.onActivity?(device, activity) }
        if watched != (device ?? kAudioObjectUnknown) { publish(settled: false) }
        checkRestore(device: device, noProcesses: activity.outputs.isEmpty && !activity.unavailable &&
                     (!protectWork || activity.protection == nil))
    }

    /// Re-check between polls, including before each individual hardware write.
    private func mayWrite(_ device: AudioDeviceID, request: Int, idle: Bool = false) -> Bool {
        guard isLatest(request) else { return false }
        if protectWork || idle {
            let activity = AudioDevice.activity(on: device)
            if protectWork && activity.protection != nil {
                DispatchQueue.main.async { self.onActivity?(device, activity) }
                return false
            }
            if idle && (activity.unavailable || !activity.outputs.isEmpty || !AudioDevice.isIdle(device)) {
                return false
            }
        }
        return isLatest(request) && device == AudioDevice.defaultOutputID()
    }

    /// Re-reads the device without changing it.
    func refresh() {
        queue.async { [self] in publish(settled: false) }
    }

    private func nextTicket() -> Int {
        latestRequest.withLock { count -> Int in
            count += 1
            return count
        }
    }

    /// Only a real pause arms the timer. A device change, a manual disable or a missing
    /// track format must never restore through the wrong profile.
    func cancelPending(protect: Bool = true, idle: Bool = false, restoreAfter delay: DeviceProfile.Restore = .off) {
        let mine = nextTicket()
        queue.async { [self] in
            protectWork = protect
            if delay == .off { restore = nil }
            restore?.delay = delay
            guard isLatest(mine) else { return }
            idleTicket = idle ? mine : nil
            restore?.quietSince = nil
        }
    }

    private func checkRestore(device: AudioDeviceID?, noProcesses: Bool) {
        guard var session = restore, let mine = idleTicket, isLatest(mine) else { return }
        guard let device, session.device == device, AudioDevice.uid(device) == session.uid else {
            restore = nil
            return
        }
        let ready = session.ready(at: ProcessInfo.processInfo.systemUptime,
                                  silent: noProcesses && AudioDevice.isIdle(device))
        restore = session
        guard ready, isLatest(mine) else { return }
        // Consume once. If an external change won the race, never undo it or retry.
        restore = nil
        guard session.owns(device: device, uid: AudioDevice.uid(device), current: AudioDevice.outputFormat(device)),
              session.written.rate == AudioDevice.nominalRate(device),
              mayWrite(device, request: mine, idle: true) else { return }
        let original = session.original
        let change = AudioDevice.apply(sampleRate: original.rate, bitDepth: original.bits,
                                       minimum: original.bits, to: device, uid: session.uid,
                                       fixed: true, restoring: session) { mayWrite(device, request: mine, idle: true) }
        let success = change != nil && waitFor(original, device: device, request: mine)
        guard isLatest(mine) else { return }
        publish(settled: true, request: mine)
        let uid = session.uid
        DispatchQueue.main.async {
            if self.isLatest(mine) { self.onRestore?(uid, success) }
        }
    }

    private func waitFor(_ target: AudioDevice.Format, device: AudioDeviceID, request: Int) -> Bool {
        let deadline = DispatchTime.now() + Self.settleTimeout
        repeat {
            guard device == AudioDevice.defaultOutputID() else { return false }
            if target.confirmed(nominal: AudioDevice.nominalRate(device),
                                physical: AudioDevice.outputFormat(device)) { return true }
            if !isLatest(request) { break }
            Thread.sleep(forTimeInterval: 0.05)
        } while DispatchTime.now() < deadline
        return false
    }

    func match(_ request: OutputRequest, on device: AudioDeviceID, uid: String,
               restoreAfter delay: DeviceProfile.Restore, protect: Bool) {
        let mine = nextTicket()
        queue.async { [self] in
            guard isLatest(mine) else { return }
            protectWork = protect
            idleTicket = nil
            restore?.quietSince = nil
            if delay == .off { restore = nil }
            guard device == AudioDevice.defaultOutputID(), AudioDevice.uid(device) == uid else {
                restore = nil
                publish(settled: true, request: mine)
                return
            }
            let before = AudioDevice.outputFormat(device)
            let originalSettled = before?.rate == AudioDevice.nominalRate(device)
            if restore?.owns(device: device, uid: uid, current: before) != true || !originalSettled {
                restore = nil
            }
            restore?.delay = delay
            guard isLatest(mine) else { return }
            let result = AudioDevice.apply(sampleRate: request.rate, bitDepth: request.depth,
                                           minimum: request.minimum, to: device, uid: uid,
                                           fixed: request.fixed) { mayWrite(device, request: mine) }
            if let result, result.changing {
                appLog.notice("switching output device to \(Int(result.target.rate), privacy: .public) Hz")
                if waitFor(result.target, device: device, request: mine),
                   originalSettled, let before, AudioDevice.uid(device) == uid {
                    restore = .recording(restore, device: device, uid: uid, before: before,
                                         after: result.target, delay: delay)
                } else {
                    restore = nil
                }
            }
            if isLatest(mine) { publish(settled: true, request: mine, target: result?.target) }
        }
    }

    private func isLatest(_ request: Int) -> Bool {
        latestRequest.withLock { $0 == request }
    }

    private func publish(settled: Bool, request: Int? = nil, target: AudioDevice.Format? = nil) {
        var current = AudioDevice.snapshot()
        current?.expected = target
        let snapshot = current
        watch(snapshot?.id)
        if let session = restore, session.device != snapshot?.id || session.uid != snapshot?.uid ||
            session.written.rate != snapshot?.rate || session.written.rate != snapshot?.physicalRate ||
            session.written.bits != snapshot?.bits || session.written.channels != snapshot?.channels {
            // A user or another application has taken over the device.
            restore = nil
        }
        DispatchQueue.main.async {
            if let request, !self.isLatest(request) { return }
            self.onSnapshot?(snapshot, settled)
        }
    }

    /// Follows the sample rate of one device, so the UI stays right when something else changes it.
    private func watch(_ device: AudioDeviceID?) {
        let target = device ?? AudioDeviceID(kAudioObjectUnknown)
        let stream = device.flatMap(AudioDevice.outputStream) ?? AudioStreamID(kAudioObjectUnknown)
        guard target != watched || stream != watchedStream else { return }
        var addr = AudioDevice.address(kAudioDevicePropertyNominalSampleRate)
        var physical = AudioDevice.address(kAudioStreamPropertyPhysicalFormat)
        if let rateListener, watchedStream != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(watchedStream, &physical, queue, rateListener)
        }
        watchedStream = stream
        if let rateListener, watched != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(watched, &addr, queue, rateListener)
        }
        watched = target
        rateListener = nil
        guard target != kAudioObjectUnknown else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.publish(settled: false)
        }
        rateListener = listener
        AudioObjectAddPropertyListenerBlock(target, &addr, queue, listener)
        if stream != kAudioObjectUnknown {
            AudioObjectAddPropertyListenerBlock(stream, &physical, queue, listener)
        }
    }
}
