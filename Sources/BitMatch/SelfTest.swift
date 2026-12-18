import CoreAudio
import Foundation

/// `BitMatch --selftest` feeds made-up playback events through the source-selection logic and
/// checks what it would ask of the output device. No real device or saved setting is touched.
@MainActor
enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        var checks = 0
        func check(_ step: String, _ ok: Bool) {
            checks += 1
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(step)")
        }
        let state = AppState(live: false)
        state.autoSwitch = true
        state.updateProfile { $0.depth = .track }

        func expect(_ step: String, source: String?, rate: Double?, depth: Int? = nil) {
            checks += 1
            let request = state.lastRequest
            let ok = state.activeSourceID == source && request?.rate == rate
                && (depth == nil || request?.depth == depth)
            if !ok { failures += 1 }
            let got = "\(state.activeSourceID ?? "nothing") @ \(request.map { "\(Int($0.rate))/\($0.depth)" } ?? "leave alone")"
            print("\(ok ? "PASS" : "FAIL")  \(step)  ->  \(got)")
        }

        let spotify = AudioDevice.OutputProcess(bundleID: "com.spotify.client", pid: 1)
        let chrome = AudioDevice.OutputProcess(bundleID: "com.google.Chrome.helper", pid: 2)
        let music = AudioDevice.OutputProcess(bundleID: "com.apple.Music", pid: 3)
        let daemon = AudioDevice.OutputProcess(bundleID: "com.example.not-an-app", pid: 4)
        // Three web views, all playing through the same kind of shared helper.
        let safari = AudioDevice.OutputProcess(bundleID: "com.apple.WebKit.GPU", pid: 10)
        let chatApp = AudioDevice.OutputProcess(bundleID: "com.apple.WebKit.GPU", pid: 11)
        let ownerless = AudioDevice.OutputProcess(bundleID: "com.apple.WebKit.GPU", pid: 12)
        let owners: [pid_t: ProcessOwner.Answer] = [10: .app("com.apple.Safari"), 11: .app("com.example.chat")]
        state.ownerOfProcess = { owners[$0] ?? .unknown }
        // Two more apps: a streaming service BitMatch knows, and a player it has never heard of.
        let bugs = AudioDevice.OutputProcess(bundleID: "kr.co.bugs.macOS", pid: 20)
        let tidal = AudioDevice.OutputProcess(bundleID: "com.tidal.desktop.helper", pid: 21)
        let stranger = AudioDevice.OutputProcess(bundleID: "com.example.player", pid: 22)
        state.runningAppName = { ["kr.co.bugs.macOS": "Bugs", "com.tidal.desktop": "TIDAL",
                                  "com.example.player": "Player"][$0] }
        func stream(_ pid: pid_t, _ codec: String, _ rate: Double) -> StreamFormat {
            StreamFormat(pid: pid, codec: codec, sampleRate: rate)
        }
        let hiRes = TrackFormat(codec: "qlac", rendition: "Lossless", sampleRate: 96000, bitDepth: 24)
        let cd = TrackFormat(codec: "qlac", rendition: "Lossless", sampleRate: 44100, bitDepth: 16)
        let playing = NowPlaying(title: "t", artist: "a", isPlaying: true)
        let paused = NowPlaying(title: "t", artist: "a", isPlaying: false)

        state.handleActivity([daemon])
        expect("an unknown background process is ignored", source: nil, rate: nil)

        state.handleActivity([chatApp])
        state.handleActivity([chatApp])
        expect("a web view inside another app is not a browser", source: nil, rate: nil)

        state.handleActivity([safari, chatApp])
        state.handleActivity([safari, chatApp])
        expect("Safari's web audio counts as a browser", source: "browser", rate: 48000, depth: 24)

        state.handleActivity([spotify, daemon])
        expect("Spotify playing uses its preset", source: "spotify", rate: 44100, depth: 24)

        state.received(hiRes, live: true)
        expect("an Apple Music track starting takes over", source: "music", rate: 96000, depth: 24)

        state.handleActivity([spotify, music])
        expect("stays on Apple Music while both play", source: "music", rate: 96000, depth: 24)

        state.playerChanged("music", paused)
        expect("pausing Apple Music hands back to Spotify", source: "spotify", rate: 44100, depth: 24)

        state.handleActivity([spotify, chrome])
        expect("a browser blip changes nothing", source: "spotify", rate: 44100)
        state.handleActivity([spotify, chrome])
        expect("a music player outranks a browser", source: "spotify", rate: 44100)

        state.playerChanged("spotify", paused)
        expect("with Spotify paused the browser is followed", source: "browser", rate: 48000, depth: 24)

        state.handleActivity([])
        expect("silence keeps the last source", source: "browser", rate: nil)

        state.playerChanged("music", playing)
        expect("resuming Apple Music returns to its track", source: "music", rate: 96000, depth: 24)

        state.received(cd, live: true)
        expect("the next track's format is applied", source: "music", rate: 44100, depth: 16)

        state.received(hiRes, live: false)
        expect("history never overrides a live format", source: "music", rate: 44100, depth: 16)

        state.setRule(.ignore, for: .music)
        expect("turning Apple Music off stops following it", source: nil, rate: nil)

        state.handleActivity([ownerless])
        state.handleActivity([ownerless])
        expect("web audio with no known owner is assumed to be a browser", source: "browser", rate: 48000, depth: 24)

        state.setRule(.fixed(88200), for: .spotify)
        state.playerChanged("spotify", playing)
        expect("a changed preset is used", source: "spotify", rate: 88200, depth: 24)

        state.updateProfile { $0.depth = .keep }
        expect("bit depth matching off keeps the device's depth", source: "spotify", rate: 88200, depth: 0)

        state.autoSwitch = false
        expect("auto-switch off leaves the device alone", source: "spotify", rate: nil)

        // Other players and the stream formats they report.
        state.autoSwitch = true
        state.updateProfile { $0.depth = .track }
        state.playerChanged("spotify", paused)
        state.handleActivity([])
        expect("with everything quiet the last source stays", source: "browser", rate: nil)

        state.handleActivity([stranger])
        state.handleActivity([stranger])
        expect("an app BitMatch doesn't know never takes over", source: "browser", rate: nil)

        state.handleActivity([bugs])
        state.handleActivity([bugs])
        expect("a known 44.1 kHz service starts on its preset", source: "kr.co.bugs.macOS", rate: 44100, depth: 24)

        state.received(stream(20, "flac", 96000), live: true)
        expect("the rate the app reports replaces the preset", source: "kr.co.bugs.macOS", rate: 96000, depth: 24)

        state.received(stream(99, "aac ", 22050), live: true)
        expect("a stream from some other process changes nothing", source: "kr.co.bugs.macOS", rate: 96000)

        state.received(stream(20, "flac", 48000), live: false)
        expect("history never overrides a live stream format", source: "kr.co.bugs.macOS", rate: 96000)

        state.handleActivity([])
        expect("a pause keeps the selection without requesting a rate", source: "kr.co.bugs.macOS", rate: nil)

        state.received(stream(21, "flac", 192000), live: true)
        state.handleActivity([tidal])
        state.handleActivity([tidal])
        expect("a format reported before playback is used once it starts", source: "com.tidal.desktop", rate: 192000, depth: 24)

        state.received(stream(21, "flac", 44100), live: true)
        expect("the next track's rate is followed", source: "com.tidal.desktop", rate: 44100, depth: 24)

        state.setRule(.fixed(88200), for: state.sources.first { $0.id == "com.tidal.desktop" }!)
        state.received(stream(21, "flac", 96000), live: true)
        expect("a fixed rate ignores what the app reports", source: "com.tidal.desktop", rate: 88200, depth: 24)

        state.handleActivity([stranger])
        state.handleActivity([stranger])
        state.setRule(.auto, for: state.sources.first { $0.id == "com.example.player" }!)
        expect("an unknown app on auto waits for a reported format", source: "com.example.player", rate: nil)

        state.received(stream(22, "lpcm", 176400), live: true)
        expect("and follows it once one arrives", source: "com.example.player", rate: 176400, depth: 24)

        state.setRule(.auto, for: .browser)
        state.handleActivity([safari])
        state.handleActivity([safari])
        expect("a browser on auto falls back to 48 kHz", source: "browser", rate: 48000, depth: 24)

        state.received(stream(10, "aac ", 44100), live: true)
        expect("and follows the rate Safari reports", source: "browser", rate: 44100, depth: 24)

        state.handleActivity([chrome])
        state.handleActivity([chrome])
        expect("a browser that reports nothing gets 48 kHz again", source: "browser", rate: 48000, depth: 24)

        // Regression: a stream announced by a silent helper is not a playback event.
        state.handleActivity([])
        state.received(stream(2, "aac ", 44100), live: true)
        check("background queue never switches a silent output", state.lastRequest == nil && state.status == .idle)
        state.handleActivity([chrome])
        check("one process observation is still a blip", state.lastRequest == nil)
        state.handleActivity([chrome])
        check("confirmed playback uses the new queue", state.lastRequest?.rate == 44100)

        let race = AppState(live: false)
        race.autoSwitch = true
        race.updateProfile { $0.depth = .track }
        race.playerChanged("music", playing)
        race.received(hiRes, live: true)
        race.playerChanged("music", paused)
        race.handleActivity([spotify])
        race.playerChanged("music", NowPlaying(title: "second", artist: "a", isPlaying: true))
        check("coming back to a new track never requests the previous 96 kHz", race.lastRequest == nil)
        race.received(hiRes, live: false)
        check("startup history cannot fill a pending track", race.lastRequest == nil)
        race.received(cd, live: true)
        check("current track uses its own format", race.lastRequest?.rate == 44100)
        race.handleActivity([music])
        race.playerChanged("music", NowPlaying(title: "second", artist: "a", isPlaying: false))
        race.received(hiRes, live: true)
        check("a late log cannot restart a paused player", race.lastRequest == nil)
        race.playerChanged("music", NowPlaying(title: "third", artist: "a", isPlaying: true))
        check("format arriving before notification is retained", race.lastRequest?.rate == 96000)

        race.playerChanged("music", paused)
        race.received(hiRes, live: true)
        race.playerChanged("music", NowPlaying(title: "another", artist: "a", isPlaying: true))
        check("a pause with changed metadata can be followed by format first", race.lastRequest?.rate == 96000)

        let target = AudioDevice.Format(rate: 96000, bits: 24, channels: 2)
        check("pending bit change is not settled", !target.confirmed(nominal: 96000,
              physical: .init(rate: 96000, bits: 16, channels: 2)))
        check("physical and nominal rates must agree", !target.confirmed(nominal: 44100, physical: target))
        check("physical format must be readable", !target.confirmed(nominal: 96000, physical: nil))
        check("a fully settled device is confirmed", target.confirmed(nominal: 96000, physical: target))
        race.show(.init(id: 10, name: "DAC", rate: 96000, bits: 24, rates: [96000], physicalRate: 48000, uid: "race-dac", transport: kAudioDeviceTransportTypeUSB),
                  settled: true)
        race.handleActivity([music])
        check("nominal rate alone cannot light the matched badge", race.status == .mismatch)
        check("out of range and incomplete logs are ignored",
              TrackFormat.parse("fpfs_ReportAudioPlaybackThroughFigLog [SampleRate 999999999]") == nil &&
              StreamFormat.parse("Creating AudioQueue with format:'aac '") == nil)
        let fast = AppState(live: false)
        fast.playerChanged("music", playing)
        fast.received(hiRes, live: true)
        fast.received(hiRes, live: true)
        fast.playerChanged("music", NowPlaying(title: "skip", artist: "a", isPlaying: true))
        check("duplicate format cannot authorize the next track", fast.lastRequest == nil)
        checkProfiles(check)
        checkRestore(check)
        checkProtection(check)
        checkManual(check)
        checkCompatibility(check)
        print(failures == 0 ? "All checks passed. (\(checks))" : "\(failures) check(s) FAILED.")
        return failures == 0
    }

    private static func checkCompatibility(_ check: (String, Bool) -> Void) {
        typealias RangeFormat = AudioStreamRangedDescription
        func pcm(_ depth: UInt32, channels: UInt32 = 2, flags: UInt32 = kAudioFormatFlagIsSignedInteger,
                 low: Double = 44100, high: Double = 192000) -> RangeFormat {
            var desc = AudioStreamBasicDescription()
            desc.mSampleRate = low
            desc.mFormatID = kAudioFormatLinearPCM
            desc.mBitsPerChannel = depth
            desc.mChannelsPerFrame = channels
            desc.mFormatFlags = flags
            return RangeFormat(mFormat: desc, mSampleRateRange: .init(mMinimum: low, mMaximum: high))
        }
        func target(_ available: [RangeFormat], current: RangeFormat? = nil, rate: Double = 96000,
                    depth: Int = 24, minimum: Int = 16, fixed: Bool = false,
                    rates: [Double] = [192000, 96000, 48000, 44100]) -> AudioStreamBasicDescription? {
            AudioDevice.plan(.init(rate: rate, depth: depth, minimum: minimum, fixed: fixed),
                             rates: rates, current: (current ?? pcm(24)).mFormat, formats: available)
        }
        let studio = [pcm(32), pcm(16), pcm(24)]
        check("variable-rate DAC uses exact 96/24", target(studio)?.mSampleRate == 96000 && target(studio)?.mBitsPerChannel == 24)
        check("16-bit DAC accepts CD", target([pcm(16)], rate: 44100)?.mBitsPerChannel == 16)
        check("16-bit DAC rejects a 24-bit source", target([pcm(16)], minimum: 24) == nil)
        check("32-bit DAC can pad 24-bit audio", target([pcm(32)], minimum: 24)?.mBitsPerChannel == 32)
        check("no silent downshift with Keep", target([pcm(16)], depth: 0) == nil)
        check("no stereo to 8-channel conversion", target([pcm(24, channels: 8)]) == nil)
        check("8-channel interface stays at 8", target([pcm(24), pcm(32, channels: 8)], current: pcm(24, channels: 8))?.mChannelsPerFrame == 8)
        check("rate-specific depth limits respected", target([pcm(24, high: 48000), pcm(16)], minimum: 24) == nil)
        check("fixed 88.2 unsupported never rounds", target(studio, rate: 88200, fixed: true) == nil)
        check("unsorted 48-family fallback picks 96", target(studio, rate: 48000, rates: [192000, 96000, 44100])?.mSampleRate == 96000)
        check("driver flags preferred", target([pcm(24, flags: 0), pcm(24)])?.mFormatFlags == kAudioFormatFlagIsSignedInteger)
        check("no advertised physical formats leaves device alone", target([]) == nil)
        var encoded = pcm(24)
        encoded.mFormat.mFormatID = kAudioFormatAC3
        check("encoded streams are excluded on both sides", target([encoded]) == nil && target(studio, current: encoded) == nil)
        check("invalid rates safely rejected", target(studio, rate: .nan) == nil && target(studio, rates: [.infinity, 0, -1]) == nil)
        check("non-finite rates do not crash display", rateNumber(.infinity) == "—" && rateNumber(.nan) == "—")
        let transports: [UInt32] = [kAudioDeviceTransportTypeAirPlay, kAudioDeviceTransportTypeBluetooth,
                                     kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeBuiltIn,
                                     kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI,
                                     kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate]
        check("wireless, built-in, display and virtual devices default to monitor", transports.allSatisfy {
            DeviceProfile.initial(transport: $0, legacyDepth: nil).mode == .monitor
        })
        // Exercise the full planner over common rates, channel layouts and source depths.
        var safe = true
        for channels: UInt32 in [1, 2, 6, 8] {
            for rate: Double in [44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000] {
                for minimum in [16, 24, 32] {
                    for bits: UInt32 in [16, 24, 32] {
                        let output = target([pcm(bits, channels: channels, high: 384000)],
                                            current: pcm(24, channels: channels), rate: rate, minimum: minimum,
                                            fixed: true, rates: [rate])
                        if bits < minimum {
                            safe = safe && output == nil
                        } else {
                            safe = safe && output?.mSampleRate == rate && output?.mBitsPerChannel == bits &&
                                   output?.mChannelsPerFrame == channels
                        }
                    }
                }
            }
        }
        check("288 simulated rate/depth/channel combinations", safe)
    }

    private static func checkManual(_ check: (String, Bool) -> Void) {
        let state = AppState(live: false)
        var snapshot = AudioDevice.Snapshot(id: 53, name: "USB", rate: 48000, bits: 24, rates: [44100, 48000],
                                            physicalRate: 48000, uid: "device", transport: kAudioDeviceTransportTypeUSB)
        state.show(snapshot, settled: false)
        let player = AudioDevice.OutputProcess(bundleID: "com.spotify.client", pid: 99)
        let safari = AudioDevice.OutputProcess(bundleID: "com.apple.WebKit.GPU", pid: 70)
        state.ownerOfProcess = { _ in .app("com.apple.Safari") }
        state.selectManual(96000)
        check("manual rejects unsupported rates", state.lastRequest == nil)
        state.selectManual(48000)
        check("manual works while paused and keeps depth", state.lastRequest == OutputRequest(rate: 48000, depth: 0, minimum: 0, fixed: true))
        check("manual verifies physical output", state.status == .matched && state.profile.mode == .follow)
        state.handleActivity([player])
        check("manual survives playback", state.lastRequest?.rate == 48000)
        state.selectManual(nil)
        check("manual release resumes profile", state.lastRequest?.rate == 44100)
        state.pin(.browser)
        check("pin waits for a silent browser", state.lastRequest == nil && !state.isFollowingPlayback)
        state.handleActivity([player, safari])
        state.handleActivity([player, safari])
        check("pinned Safari beats a player", state.activeSourceID == "browser" && state.lastRequest?.rate == 48000)
        check("diagnostics list both active apps", state.audibleApps.count == 2)
        state.handleActivity([player])
        check("pin blocks competing player during pause", state.lastRequest == nil)
        state.setRule(.ignore, for: .browser)
        check("ignoring the pinned app releases the session", state.pinnedID == nil && state.lastRequest?.rate == 44100)
        state.selectManual(48000)
        state.handleActivity([player], protection: .input)
        state.selectManual(44100)
        check("manual cannot bypass active input", state.lastRequest == nil && state.manualRate == nil)
        state.handleActivity([player])
        state.selectManual(48000)
        state.autoSwitch = false
        state.selectManual(48000)
        check("master switch overrides manual", state.manualRate == nil && state.lastRequest == nil)
        state.autoSwitch = true
        state.pin(.spotify)
        state.selectManual(48000)
        snapshot.uid = "display"
        snapshot.transport = kAudioDeviceTransportTypeDisplayPort
        state.show(snapshot, settled: false)
        check("output change clears session overrides", state.pinnedID == nil && state.manualRate == nil)
        state.selectManual(48000)
        check("monitor-only blocks manual writes", state.lastRequest == nil)
        check("previews and tests cannot check for updates", !state.updates.available && !state.updates.automatic)
    }

    private static func checkProtection(_ check: (String, Bool) -> Void) {
        let s = AppState(live: false)
        var usb = AudioDevice.Snapshot(id: 3, name: "USB", rate: 48000, bits: 24, rates: [44100, 48000],
                                       physicalRate: 48000, uid: "port", transport: kAudioDeviceTransportTypeUSB)
        s.show(usb, settled: false)
        let player = AudioDevice.OutputProcess(bundleID: "com.spotify.client", pid: 77)
        let zoom = AudioDevice.OutputProcess(bundleID: "us.zoom.xos.helper", pid: 78)
        let activity = AudioDevice.Activity(outputs: [player, zoom])
        check("Zoom helper protects muted calls", activity.protection == .meeting)
        check("unrelated bundle cannot trigger studio protection", WorkProtection.reason(bundle: "com.apple.logic100") == nil)
        check("Logic protects mixes", WorkProtection.reason(bundle: "com.apple.logic10") == .studio)
        check("capture without any output is protected", AudioDevice.Activity(hasInput: true).protection == .input)
        check("missing process list blocks writes", AudioDevice.Activity(unavailable: true).protection == .unavailable)
        s.handleActivity([player])
        check("Spotify preset identified", s.lastRequest?.rate == 44100 && s.formatOrigin == L("Preset · unverified", "지정 값 · 원본 미확인"))
        s.handleActivity([player], protection: activity.protection)
        check("call cancels pending playback", !s.canSwitch && s.lastRequest == nil && s.protected)
        s.handleActivity([player], protection: .input)
        check("protection survives change of reason", s.lastRequest == nil && s.protected)
        s.handleActivity([player])
        check("after call resumes current playback", s.lastRequest?.rate == 44100 && !s.protected)
        s.handleActivity([player], protection: .studio)
        s.protectWork = false
        check("protection opt out works", s.canSwitch && s.lastRequest != nil)
        s.protectWork = true
        check("protection opt in cancels again", !s.canSwitch && s.lastRequest == nil)
        s.handleActivity([])
        check("no playback when protection ends never requests output", s.lastRequest == nil)
        for i in 0..<25 {
            usb.physicalRate = i.isMultiple(of: 2) ? 44100 : 48000
            s.show(usb, settled: true)
            s.show(usb, settled: false)
        }
        check("history capped at 20 with confirmed changes first", s.history.count == 20 && s.history.first?.to == 44100)
        s.clearHistory()
        usb.uid = "other"
        usb.physicalRate = 48000
        s.show(usb, settled: true)
        check("switching devices is not a format change", s.history.isEmpty)
        usb.bits = 32
        s.show(usb, settled: false)
        s.show(usb, settled: true)
        check("depth-only change recorded exactly once", s.history.count == 1 && s.history.first?.after == 32)
    }

    private static func checkProfiles(_ check: (String, Bool) -> Void) {
        let state = AppState(live: false)
        let usb = AudioDevice.Snapshot(id: 5, name: "Output", rate: 48000, bits: 24,
                                       rates: [44100, 48000, 96000], physicalRate: 48000,
                                       uid: "usb-a", transport: kAudioDeviceTransportTypeUSB)
        var other = usb
        other.id = 6
        other.uid = "usb-b"
        let cd = TrackFormat(codec: "qlac", rendition: "Lossless", sampleRate: 44100, bitDepth: 16)
        let high = TrackFormat(codec: "qlac", rendition: "Lossless", sampleRate: 44100, bitDepth: 24)
        state.show(usb, settled: true)
        check("USB defaults to smart depth and 30 seconds", state.profile == DeviceProfile())
        state.received(cd, live: true)
        check("Smart prefers 24 for CD", state.lastRequest?.depth == 24 && state.lastRequest?.minimum == 16)
        state.received(high, live: true)
        check("Smart keeps 24 for a 24-bit track", state.lastRequest?.depth == 24 && state.lastRequest?.minimum == 24)
        var failed = usb
        failed.rate = 44100
        failed.physicalRate = 44100
        failed.channels = 2
        failed.bits = 16
        failed.expected = .init(rate: 44100, bits: 24, channels: 2)
        state.received(cd, live: true)
        state.show(failed, settled: true)
        check("a rejected Smart depth is visible", state.status == .mismatch)
        failed.expected = .init(rate: 44100, bits: 16, channels: 2)
        state.show(failed, settled: true)
        check("a confirmed 16-bit fallback can carry a CD", state.status == .matched)
        check("Smart preserves higher precision", DeviceProfile.Depth.smart.preferred(source: 32) == 32)
        state.updateProfile { $0.depth = .track }
        state.received(cd, live: true)
        check("Track requests the original 16 bits", state.lastRequest?.depth == 16)
        state.updateProfile { $0.depth = .keep }
        check("Keep leaves bit depth untouched", state.lastRequest?.depth == 0)
        state.updateProfile { $0.mode = .fixed; $0.fixedRate = 48000; $0.restore = .short }
        check("fixed rate is an exact request", state.lastRequest?.rate == 48000 && state.lastRequest?.fixed == true)
        state.updateProfile { $0.fixedRate = 192000 }
        check("unavailable fixed rate never falls back silently", state.lastRequest == nil)
        state.updateProfile { $0.fixedRate = 48000 }
        state.setRule(.fixed(88200), for: .spotify)
        state.show(other, settled: true)
        check("hot-plug waits for fresh playback", state.lastRequest == nil && state.activeSourceID == nil)
        check("same name with a different UID is a new profile",
              state.profile == DeviceProfile() && state.rule(for: .spotify) == .fixed(44100))
        var reconnected = usb
        reconnected.id = 9
        state.show(reconnected, settled: true)
        check("reconnection reloads the original profile by UID",
              state.profile.mode == .fixed && state.profile.depth == .keep &&
              state.profile.restore == .short && state.rule(for: .spotify) == .fixed(88200))
        state.updateProfile { $0.mode = .monitor }
        state.received(high, live: true)
        check("monitor displays the track without a request", state.lastRequest == nil && state.sourceRate == 44100)
        state.autoSwitch = false
        state.updateProfile { $0.mode = .follow }
        check("global off overrides the device", state.lastRequest == nil)
        state.show(nil, settled: false)
        check("unplug clears pending format", state.lastRequest == nil && state.deviceUID == nil)
        let passive: [UInt32] = [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort,
                                kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeVirtual,
                                kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAirPlay,
                                kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
        check("displays, internal, wireless and virtual outputs start in monitor mode",
              passive.allSatisfy { DeviceProfile.initial(transport: $0, legacyDepth: nil).mode == .monitor })
        check("preserve an explicit depth setting from 0.2",
              DeviceProfile.initial(transport: nil, legacyDepth: false).depth == .keep &&
              DeviceProfile.initial(transport: nil, legacyDepth: true).depth == .track)
        check("legacy source presets remain the fallback",
              DeviceProfile().rule(for: .spotify, legacy: ["spotify": .fixed(96000)]) == .fixed(96000))
        check("missing UID cannot write a persistent profile",
              ProfileLibrary().profile(uid: nil, transport: nil).mode == .monitor)
        check("16-bit-only DAC can still play a CD in Smart mode",
              AudioDevice.chooseDepth(preferred: 24, minimum: 16, current: 16, supported: [16]) == 16)
        check("no 24-bit to 16-bit downgrade",
              AudioDevice.chooseDepth(preferred: 24, minimum: 24, current: 16, supported: [16]) == nil)
        check("32-bit carrier is allowed",
              AudioDevice.chooseDepth(preferred: 24, minimum: 24, current: 32, supported: [16, 32]) == 32)
        check("Keep never silently substitutes a different depth",
              AudioDevice.chooseDepth(preferred: 0, minimum: 16, current: 24, supported: [16, 32]) == nil)
        check("a valid exact rate beats multiples",
              AudioDevice.bestRate(for: 44100, among: [44100, 48000, 88200]) == 44100)
    }

    private static func checkRestore(_ check: (String, Bool) -> Void) {
        let original = AudioDevice.Format(rate: 48000, bits: 32, channels: 2)
        let cd = AudioDevice.Format(rate: 44100, bits: 24, channels: 2)
        let high = AudioDevice.Format(rate: 96000, bits: 24, channels: 2)
        let first = RestoreSession.recording(nil, device: 5, uid: "usb", before: original, after: cd, delay: .normal)
        guard var next = RestoreSession.recording(first, device: 5, uid: "usb", before: cd, after: high, delay: .normal)
        else { check("a real switch creates a restore session", false); return }
        check("two tracks retain the pre-session format", next.original == original && next.written == high)
        check("restore waits the entire interval", !next.ready(at: 100, silent: true) && !next.ready(at: 129, silent: true))
        check("another app interrupts the countdown", !next.ready(at: 130, silent: false) && !next.ready(at: 140, silent: true))
        check("restoration is due after uninterrupted silence", next.ready(at: 170, silent: true))
        check("a user change revokes the restore", !next.owns(device: 5, uid: "usb", current: cd))
        check("device ID reuse cannot restore a different DAC", !next.owns(device: 5, uid: "other", current: high))
        check("a disconnected device cannot be restored", !next.owns(device: nil, uid: nil, current: nil))
        check("a subsequent change after manual control gets a fresh baseline",
              RestoreSession.recording(next, device: 5, uid: "usb", before: cd, after: high, delay: .normal)?.original == cd)
        check("disabling restore clears the baseline",
              RestoreSession.recording(first, device: 5, uid: "usb", before: cd, after: high, delay: .off) == nil)
        check("returning to the pre-session format cancels the restore",
              RestoreSession.recording(first, device: 5, uid: "usb", before: cd, after: original, delay: .normal) == nil)
    }
}
