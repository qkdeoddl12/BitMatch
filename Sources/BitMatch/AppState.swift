import AppKit
import CoreAudio
import ServiceManagement

struct NowPlaying: Equatable {
    var title: String?
    var artist: String?
    var isPlaying: Bool
    var persistentID: String? = nil

    func sameItem(as other: NowPlaying) -> Bool {
        if let a = persistentID, let b = other.persistentID { return a == b }
        return title != nil && title == other.title && artist == other.artist
    }
}

@MainActor
final class AppState: ObservableObject {
    enum MatchStatus { case idle, switching, matched, mismatch }

    enum MenuBarStyle: String, CaseIterable {
        case iconAndRate, rateOnly, iconOnly
    }

    // What is playing
    @Published private(set) var sources: [Source] = Source.builtIn
    private var legacyRules: [String: SourceRule] = [:]
    private var profiles: ProfileLibrary
    @Published private(set) var profile = DeviceProfile(depth: .track)
    @Published private(set) var deviceUID: String?
    @Published private(set) var restoreProblem: String?
    @Published private(set) var activeSourceID: String?
    // Keep the last selection for display, never as authority to change a silent device.
    @Published private(set) var isFollowingPlayback = false
    @Published private(set) var nowPlaying: [String: NowPlaying] = [:]
    /// The format of Apple Music's current track.
    @Published private(set) var trackFormat: TrackFormat?
    /// What the followed app's own media engine last reported, when its rule is "auto".
    @Published private(set) var activeStream: StreamFormat?
    /// The source whose rule picker is open in the popover.
    @Published var expandedSourceID: String?
    enum Panel { case apps, profile, diagnostics, manual }
    @Published private(set) var manualRate: Double?
    @Published private(set) var pinnedID: String?
    @Published var showUpdates = false
    let updates: Updates

    @Published var panel = Panel.apps
    @Published private(set) var protectionReason: WorkProtection?
    @Published private(set) var audibleApps: [String] = []
    @Published private(set) var history: [OutputChange] = []
    @Published var protectWork = true {
        didSet {
            if protected { manualRate = nil }
            if live { UserDefaults.standard.set(protectWork, forKey: "protectWork") }
            applyActive()
        }
    }
    var protected: Bool { protectWork && protectionReason != nil }
    func clearHistory() { history = [] }


    // Output device
    @Published private(set) var deviceName: String?
    @Published private(set) var deviceRate: Double?
    @Published private(set) var deviceBits: Int?
    @Published private(set) var physicalRate: Double?
    private var deviceID: AudioDeviceID?
    private var expectedOutput: AudioDevice.Format?
    private var deviceChannels: UInt32?
    @Published private(set) var deviceRates: [Double] = []
    @Published private(set) var isSwitching = false

    @Published var problem: String?
    @Published private(set) var launchAtLogin = false

    @Published var autoSwitch: Bool {
        didSet {
            if !autoSwitch { manualRate = nil }
            if live { UserDefaults.standard.set(autoSwitch, forKey: "autoSwitch") }
            applyActive()
        }
    }
    var matchBitDepth: Bool { profile.depth != .keep }
    var canSwitch: Bool { autoSwitch && profile.mode != .monitor && !protected }

    @Published var menuBarStyle: MenuBarStyle {
        didSet {
            if live { UserDefaults.standard.set(menuBarStyle.rawValue, forKey: "menuBarStyle") }
        }
    }

    /// The format most recently asked of the output device, or nil if the device is being left alone.
    private(set) var lastRequest: OutputRequest?

    /// False for previews and self-tests, which must not touch hardware or saved settings.
    private let live: Bool

    private let devices = DeviceController()
    private var watcher: LogWatcher?

    // Playback tracking. `streak` counts consecutive activity checks in which a source was playing.
    private var streak: [String: Int] = [:]
    private var playing: [String: Bool] = [:]           // what Music and Spotify last announced
    private var graceUntil: [String: Date] = [:]        // trust an announcement until the next check confirms it
    private var audibleSince: [String: Date] = [:]
    private var notApps: Set<String> = []               // bundle IDs already ruled out as sources
    private var helperOwners: [pid_t: ProcessOwner.Answer] = [:]   // shared web helpers playing right now
    /// The newest stream format each process reported, numbered in order of arrival.
    private var streams: [pid_t: (format: StreamFormat, order: Int)] = [:]
    private var streamsSeen = 0
    /// The processes each source was last heard playing from.
    private var sourcePIDs: [String: Set<pid_t>] = [:]

    /// Who a shared web helper is playing for. Replaced by the self-test.
    var ownerOfProcess: (pid_t) -> ProcessOwner.Answer = ProcessOwner.of
    /// The display name of a running, regular app, or nil if the bundle ID is not one.
    /// Replaced by the self-test.
    var runningAppName: (String) -> String? = { bundle in
        guard bundle != Bundle.main.bundleIdentifier,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
              app.activationPolicy == .regular
        else { return nil }
        return app.localizedName ?? bundle
    }

    private var lastLiveFormat = Date.distantPast
    private var waitingForMusicFormat = false
    private var unpairedMusicFormat = false
    private var musicGeneration = 0
    private var lastResync = Date.distantPast

    /// `live: false` builds an inert instance for previews and self-tests.
    init(live: Bool = true) {
        self.live = live
        updates = Updates(live: live)
        let defaults = UserDefaults.standard
        profiles = ProfileLibrary(defaults: live ? defaults : nil)
        autoSwitch = live ? (defaults.object(forKey: "autoSwitch") as? Bool ?? true) : true
        menuBarStyle = MenuBarStyle(rawValue: defaults.string(forKey: "menuBarStyle") ?? "") ?? .iconAndRate
        guard live else { return }

        protectWork = defaults.object(forKey: "protectWork") as? Bool ?? true
        let savedRules = defaults.dictionary(forKey: "sourceRules") as? [String: String] ?? [:]
        let savedNames = defaults.dictionary(forKey: "sourceNames") as? [String: String] ?? [:]
        legacyRules = savedRules.compactMapValues(SourceRule.init(storage:))
        // Known players that are installed are listed from the start, and so are the apps the
        // user gave a rule to, even when they are not running.
        var extra = Source.installedKnownApps()
        let listed = Set((Source.builtIn + extra).map(\.id))
        extra += legacyRules
            .filter { !listed.contains($0.key) && $0.value != .ignore }
            .map { id, _ in
                var source = Source.known(forAppBundle: id)
                    ?? Source(id: id, kind: .other, name: id, defaultRule: .ignore)
                source.name = savedNames[id] ?? source.name
                return source
            }
        sources += extra.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        appLog.notice("loaded \(self.sources.count) playback rules")
        start()
    }

    private func start() {
        launchAtLogin = SMAppService.mainApp.status == .enabled

        devices.onSnapshot = { [weak self] snapshot, settled in
            Task { @MainActor in self?.show(snapshot, settled: settled) }
        }
        devices.onDefaultDeviceChange = { [weak self] in
            Task { @MainActor in self?.outputChanged() }
        }
        devices.onActivity = { [weak self] device, processes in
            Task { @MainActor in
                guard let self, let device, self.deviceID == device else { return }
                self.handleActivity(processes.outputs, protection: processes.protection)
            }
        }
        devices.onRestore = { [weak self] uid, restored in
            Task { @MainActor in
                guard let self, self.deviceUID == uid else { return }
                self.restoreProblem = restored ? nil : L("Couldn’t restore the original output format.",
                                                        "원래 출력 포맷으로 복구하지 못했습니다.")
            }
        }
        devices.start()

        let watcher = LogWatcher(
            onFormat: { [weak self] format, live in
                Task { @MainActor in self?.received(format, live: live) }
            },
            onStream: { [weak self] stream, live in
                Task { @MainActor in self?.received(stream, live: live) }
            },
            onFailure: { [weak self] message in
                Task { @MainActor in self?.problem = message }
            }
        )
        watcher.start()
        self.watcher = watcher

        // Both players broadcast every track and play-state change. No permission needed.
        observePlayer(Source.music.id, notification: "com.apple.Music.playerInfo")
        observePlayer(Source.spotify.id, notification: "com.spotify.client.PlaybackStateChanged")

        // Sleep can leave the log stream stuck and the device back at its old rate.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            appLog.notice("woke from sleep; restarting the log stream")
            watcher.restart()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self?.outputChanged()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in watcher.stop() }
    }

    private func observePlayer(_ id: String, notification: String) {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(notification), object: nil, queue: .main
        ) { [weak self] note in
            let info = NowPlaying(
                title: note.userInfo?["Name"] as? String,
                artist: note.userInfo?["Artist"] as? String,
                isPlaying: note.userInfo?["Player State"] as? String == "Playing",
                persistentID: note.userInfo?["PersistentID"].map { String(describing: $0) }
            )
            Task { @MainActor in self?.playerChanged(id, info) }
        }
    }

    // MARK: Inputs

    func playerChanged(_ id: String, _ info: NowPlaying) {
        if id == Source.music.id {
            musicGeneration += 1
            // The player's notification and the log arrive independently, in either order.
            let justReported = unpairedMusicFormat && Date().timeIntervalSince(lastLiveFormat) < 1
            if !justReported && nowPlaying[id]?.sameItem(as: info) != true &&
                (info.isPlaying || (nowPlaying[id] != nil && info.title != nil)) {
                trackFormat = nil
                waitingForMusicFormat = info.isPlaying
            }
            if !info.isPlaying { waitingForMusicFormat = false }
            unpairedMusicFormat = false
        }
        nowPlaying[id] = info
        playing[id] = info.isPlaying
        if info.isPlaying {
            graceUntil[id] = Date().addingTimeInterval(5)
            if live, id == Source.music.id { expectFormatSoon() }
        }
        if !reevaluate() { refreshRequest() }
        if live { devices.pollActivityNow() }
    }

    func received(_ format: TrackFormat, live: Bool) {
        // History is only a fallback for the track that was already playing at launch.
        if !live, trackFormat != nil || waitingForMusicFormat || lastLiveFormat != .distantPast { return }
        if live {
            // A fresh format line means Music started rendering this instant.
            let now = Date()
            let duplicate = trackFormat == format && now.timeIntervalSince(lastLiveFormat) < 0.2
                && playing[Source.music.id] != false
            if !duplicate { unpairedMusicFormat = !waitingForMusicFormat }
            lastLiveFormat = now
            waitingForMusicFormat = false
            // A late log line must not undo an explicit pause.
            if playing[Source.music.id] != false {
                graceUntil[Source.music.id] = Date().addingTimeInterval(5)
            }
        }
        // Music often logs the same format twice in a row; only note real changes.
        if format != trackFormat {
            appLog.notice("""
                track format (\(live ? "live" : "history", privacy: .public)): \
                \(format.codec, privacy: .public) \(Int(format.sampleRate), privacy: .public) Hz \
                \(format.bitDepth, privacy: .public)-bit
                """)
        }
        problem = nil
        trackFormat = format
        if !reevaluate(), activeSourceID == Source.music.id { refreshRequest() }
    }

    /// An app's media engine announced the stream it is about to play.
    func received(_ stream: StreamFormat, live: Bool) {
        // History only fills in for processes that have not reported since launch.
        if !live, streams[stream.pid] != nil { return }
        streamsSeen += 1
        streams[stream.pid] = (stream, streamsSeen)
        if streams.count > 64 {
            // Keep the newer half. Processes that matter report again with their next stream.
            let cutoff = streams.values.map(\.order).sorted()[streams.count / 2]
            streams = streams.filter { $0.value.order >= cutoff }
        }
        guard let source = activeSource, sourcePIDs[source.id]?.contains(stream.pid) == true else {
            // Not the app being followed, at least not yet. Kept in case it starts playing.
            appLog.info("""
                stream format from pid \(stream.pid, privacy: .public): \
                \(stream.codec, privacy: .public) \(Int(stream.sampleRate), privacy: .public) Hz
                """)
            return
        }
        appLog.notice("""
            stream format (\(live ? "live" : "history", privacy: .public)) from \(source.id, privacy: .public): \
            \(stream.codec, privacy: .public) \(Int(stream.sampleRate), privacy: .public) Hz
            """)
        refreshRequest()
    }

    /// The stream format a source's own processes last reported.
    private func stream(for source: Source) -> StreamFormat? {
        guard source.kind != .music, source.canReportFormat else { return nil }
        return (sourcePIDs[source.id] ?? [])
            .compactMap { streams[$0] }
            .max { $0.order < $1.order }?
            .format
    }

    /// Applies again if the active source now calls for something other than what was last asked.
    private func refreshRequest() {
        let wanted = wantedFormat()
        if wanted != lastRequest {
            applyActive()
        } else {
            noteActiveStream()
        }
    }

    private func noteActiveStream() {
        let current = activeSource.flatMap { rule(for: $0) == .auto ? stream(for: $0) : nil }
        if current != activeStream { activeStream = current }
    }

    /// Music says something is playing, so a format line should have just arrived or be about to.
    /// If none shows up, ask the watcher to check whether its log stream has gone quiet.
    private func expectFormatSoon() {
        let announced = Date()
        let generation = musicGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, self.musicGeneration == generation else { return }
            let sawFormat = !self.waitingForMusicFormat && self.lastLiveFormat > announced.addingTimeInterval(-4)
            guard !sawFormat, Date().timeIntervalSince(self.lastResync) > 15 else { return }
            self.lastResync = Date()
            self.watcher?.resync(since: announced.addingTimeInterval(-1))
        }
    }

    func handleActivity(_ processes: [AudioDevice.OutputProcess], protection: WorkProtection? = nil) {
        let wasProtected = protected
        if protectionReason != protection { protectionReason = protection }
        if protected { manualRate = nil }
        var playingNow = Set<String>()
        var pidsNow: [String: Set<pid_t>] = [:]
        func heard(_ id: String, from pid: pid_t) {
            playingNow.insert(id)
            pidsNow[id, default: []].insert(pid)
        }
        var found = sources
        let helperPIDs = Set(processes.filter { Source.isSharedWebHelper($0.bundleID) }.map(\.pid))
        helperOwners = helperOwners.filter { helperPIDs.contains($0.key) }
        for process in processes {
            guard !process.bundleID.isEmpty else { continue }
            var processBundle = process.bundleID
            if Source.isSharedWebHelper(processBundle) {
                // Safari's sound and a video inside a chat app come from the same kind of helper,
                // so go by the app that owns this one.
                switch helperOwner(of: process.pid) {
                case .app(let owner):
                    processBundle = owner
                case .notAnApp:
                    continue
                case .unknown:
                    // Can't tell, so assume the usual case: a browser.
                    heard(Source.browser.id, from: process.pid)
                    continue
                }
            }
            if let id = Source.builtInID(forProcessBundle: processBundle) {
                heard(id, from: process.pid)
                continue
            }
            let known = Source.known(forAppBundle: Source.appBundle(forProcessBundle: processBundle))
            let bundle = known?.id ?? Source.appBundle(forProcessBundle: processBundle)
            if found.contains(where: { $0.id == bundle }) {
                heard(bundle, from: process.pid)
            } else if !notApps.contains(bundle) {
                // Only real apps count: no daemons, no agents, and not BitMatch itself.
                if let name = runningAppName(bundle) {
                    var source = known ?? Source(id: bundle, kind: .other, name: name, defaultRule: .ignore)
                    source.name = name
                    found.append(source)
                    heard(bundle, from: process.pid)
                } else {
                    notApps.insert(bundle)
                }
            }
        }
        // Keep pre-roll formats in streams, but only a currently active PID may cause a write.
        sourcePIDs = pidsNow
        // Forget apps that went quiet and were never given a rule.
        found.removeAll { source in
            source.kind == .other && !playingNow.contains(source.id)
                && source.defaultRule == .ignore && rule(for: source) == .ignore && expandedSourceID != source.id
        }
        if found != sources { sources = found }
        let names = found.filter { playingNow.contains($0.id) }.map(\.name)
        if names != audibleApps { audibleApps = names }
        for source in sources {
            streak[source.id] = playingNow.contains(source.id) ? (streak[source.id] ?? 0) + 1 : 0
        }
        if !reevaluate() {
            if wasProtected != protected { applyActive() } else { refreshRequest() }
        }
    }

    /// Looks up the owner once per helper, for as long as that helper keeps playing.
    private func helperOwner(of pid: pid_t) -> ProcessOwner.Answer {
        if let known = helperOwners[pid] { return known }
        let answer = ownerOfProcess(pid)
        helperOwners[pid] = answer
        let owner: String
        switch answer {
        case .app(let bundle): owner = bundle
        case .notAnApp: owner = "a background process"
        case .unknown: owner = "an unknown owner"
        }
        appLog.notice("web audio from pid \(pid, privacy: .public) belongs to \(owner, privacy: .public)")
        return answer
    }

    private func outputChanged() {
        show(nil, settled: false)
        devices.refresh()
        devices.pollActivityNow()
    }

    func show(_ snapshot: AudioDevice.Snapshot?, settled: Bool) {
        let changed = deviceID != snapshot?.id || deviceUID != snapshot?.uid
        if !changed, let old = physicalRate, let oldBits = deviceBits,
           let next = snapshot?.physicalRate, let nextBits = snapshot?.bits,
           old != next || oldBits != nextBits {
            let event = OutputChange(device: deviceName ?? "—", from: old, before: oldBits, to: next, after: nextBits)
            history = [event] + history.prefix(19)
        }
        deviceID = snapshot?.id
        deviceName = snapshot?.name
        deviceRate = snapshot?.rate
        deviceBits = snapshot?.bits
        deviceRates = snapshot?.rates ?? []
        physicalRate = snapshot?.physicalRate
        deviceChannels = snapshot?.channels
        if changed || settled { expectedOutput = changed ? nil : snapshot?.expected }
        if settled || changed { isSwitching = false }
        guard changed else { return }

        // Never carry over a stale playback decision to an output with different rules.
        if live { devices.cancelPending() }
        deviceUID = snapshot?.uid
        profile = profiles.profile(uid: deviceUID, transport: snapshot?.transport)
        if live, snapshot != nil {
            appLog.notice("output profile: \(self.profile.mode.rawValue, privacy: .public), \(self.profile.depth.rawValue, privacy: .public)")
        }
        restoreProblem = nil
        expandedSourceID = nil
        activeSourceID = nil
        manualRate = nil
        pinnedID = nil
        isFollowingPlayback = false
        activeStream = nil
        lastRequest = nil
        streak.removeAll()
        audibleApps = []
        protectionReason = nil
        sourcePIDs.removeAll()
        audibleSince.removeAll()
        graceUntil.removeAll()
        if live {
            let names = UserDefaults.standard.dictionary(forKey: "sourceNames") as? [String: String] ?? [:]
            for (id, rule) in profile.rules.sorted(by: { $0.key < $1.key })
                where rule != "ignore" && !sources.contains(where: { $0.id == id }) {
                sources.append(Source.known(forAppBundle: id) ??
                    Source(id: id, kind: .other, name: names[id] ?? id, defaultRule: .ignore))
            }
            devices.pollActivityNow()
        }
    }

    // MARK: Choosing the source

    private func isAudible(_ source: Source, at now: Date) -> Bool {
        let checks = streak[source.id] ?? 0
        switch source.kind {
        case .music, .spotify:
            // These announce play and pause themselves, so they can be trusted on the first sighting.
            if playing[source.id] == false { return false }
            return checks >= 1 || (graceUntil[source.id] ?? .distantPast) > now
        case .browser, .other:
            // Everything else has to keep playing for two checks, which filters out blips.
            return checks >= 2
        }
    }

    /// Picks the source to follow and applies its rule if the choice changed. Returns true if it did.
    @discardableResult
    private func reevaluate() -> Bool {
        let now = Date()
        for source in sources {
            if rule(for: source) != .ignore, isAudible(source, at: now) {
                if audibleSince[source.id] == nil { audibleSince[source.id] = now }
            } else {
                audibleSince[source.id] = nil
            }
        }
        if let id = pinnedID, !sources.contains(where: { $0.id == id && rule(for: $0) != .ignore }) {
            pinnedID = nil
        }
        // Highest rank wins; within a rank, whichever started most recently.
        let best = sources.filter { pinnedID == nil || pinnedID == $0.id }
            .compactMap { source in audibleSince[source.id].map { (source: source, since: $0) } }
            .max { ($0.source.rank, $0.since) < ($1.source.rank, $1.since) }?
            .source

        // When nothing is audible, stay on the last source instead of guessing.
        var next = best?.id ?? pinnedID ?? activeSourceID
        if let id = next, sources.first(where: { $0.id == id }).map({ rule(for: $0) == .ignore }) ?? true {
            next = nil
        }
        let audible = best != nil
        guard next != activeSourceID || isFollowingPlayback != audible else { return false }
        isFollowingPlayback = audible
        activeSourceID = next
        appLog.notice("now following: \(next ?? "nothing", privacy: .public)")
        // Changing players alone must not reapply a manual choice.
        if manualRate == nil { applyActive() } else { refreshRequest() }
        return true
    }

    // MARK: Derived state

    var activeSource: Source? {
        sources.first { $0.id == activeSourceID }
    }

    func rule(for source: Source) -> SourceRule {
        profile.rule(for: source, legacy: legacyRules)
    }

    /// The sample rate the active source calls for.
    var sourceRate: Double? {
        guard let source = activeSource else { return nil }
        switch rule(for: source) {
        case .auto:
            if source.kind == .music { return trackFormat?.sampleRate }
            return activeStream?.sampleRate ?? source.presetRate
        case .fixed(let rate): return rate
        case .ignore: return nil
        }
    }

    /// The Apple Music track format, when Apple Music is the source being followed.
    private var followedTrack: TrackFormat? {
        guard let source = activeSource, source.kind == .music, rule(for: source) == .auto else { return nil }
        return trackFormat
    }

    /// True while the followed app is on "auto" but has given BitMatch nothing to go on.
    private var isWaitingForFormat: Bool {
        guard let source = activeSource, source.kind != .music, rule(for: source) == .auto else { return false }
        return activeStream == nil && source.presetRate == nil
    }

    var sourceLabel: String {
        activeSource?.name ?? L("Source", "소스")
    }

    var sourceDetail: String {
        guard sourceRate != nil else { return "—" }
        if let track = followedTrack {
            return track.isLossless ? "\(track.bitDepth)-bit · \(track.codecName)" : track.codecName
        }
        if let stream = activeStream { return stream.codecName }
        return L("Preset", "지정 값")
    }

    var sourceCaption: String {
        if isWaitingForFormat { return L("No format reported · pick a rate below", "형식 정보 없음 · 아래에서 값 선택") }
        guard sourceRate != nil else { return L("Waiting for playback", "재생 대기 중") }
        if let track = followedTrack { return track.qualityLabel }
        if activeStream != nil { return L("Reported by the app", "앱이 알려 준 형식") }
        return L("Set per app below", "아래에서 앱별 설정")
    }

    var formatOrigin: String {
        guard isFollowingPlayback, sourceRate != nil else { return L("Waiting", "재생 대기") }
        if followedTrack != nil { return L("Track report", "곡 정보") }
        if activeStream != nil { return L("App report", "앱 보고 값") }
        return L("Preset · unverified", "지정 값 · 원본 미확인")
    }

    var qualityNote: String {
        if protected, let reason = protectionReason { return reason.message }
        guard isFollowingPlayback, let sourceRate else { return L("Waiting for audio.", "재생 정보를 기다리고 있습니다.") }
        guard let physicalRate, let deviceRate else { return L("Output unconfirmed.", "실제 출력을 확인할 수 없습니다.") }
        if physicalRate != deviceRate || sourceRate != physicalRate {
            return L("Rate conversion is possible.", "재생 중 샘플레이트가 변환될 수 있습니다.")
        }
        if let track = followedTrack, track.bitDepth > (deviceBits ?? 0) {
            return L("Output depth is low or unknown.", "출력 비트뎁스가 낮거나 확인되지 않았습니다.")
        }
        if audibleApps.count > 1 {
            return L("Multiple apps may be mixed.", "여러 앱의 소리가 섞일 수 있습니다.")
        }
        if followedTrack == nil && activeStream == nil {
            return L("Output matches a preset. Track format unknown.", "지정 값과 일치합니다. 원본 형식은 알 수 없습니다.")
        }
        return L("Rates agree. Bit-perfect playback is unverified.", "샘플레이트가 같습니다. 비트 퍼펙트 여부는 알 수 없습니다.")
    }

    var activeNowPlaying: NowPlaying? {
        guard let id = activeSourceID, let info = nowPlaying[id], info.title != nil else { return nil }
        return info
    }

    var status: MatchStatus {
        guard canSwitch, isFollowingPlayback || manualRate != nil, let rate = deviceRate else { return .idle }
        if isSwitching { return .switching }
        guard let target = lastRequest ?? wantedFormat(), let physicalRate, let bits = deviceBits else { return .idle }
        if rate != target.rate || physicalRate != target.rate || bits < target.minimum { return .mismatch }
        if let expectedOutput {
            if bits != expectedOutput.bits || deviceChannels != expectedOutput.channels { return .mismatch }
        } else if bits < target.depth { return .mismatch }
        return .matched
    }

    var statusLabel: String {
        switch status {
        case .idle:
            if protected { return L("Protected", "작업 보호 중") }
            if !canSwitch { return L("Monitor", "표시만") }
            return L("Idle", "대기 중")
        case .switching: return L("Switching", "전환 중")
        case .matched:
            if manualRate != nil { return L("Manual", "수동") }
            if profile.mode == .fixed { return L("Fixed", "고정") }
            return L("Matched", "일치")
        case .mismatch: return L("Mismatch", "불일치")
        }
    }

    /// Explains a mismatch that will not resolve by itself.
    var mismatchNote: String? {
        guard status == .mismatch, let wanted = lastRequest?.rate, let rate = deviceRate else { return nil }
        let device = deviceName ?? L("This device", "이 장치")
        if let physicalRate, rate == wanted, physicalRate != rate {
            return L("The device still reports \(formatRate(physicalRate)) on its physical output.",
                     "장치의 실제 출력은 아직 \(formatRate(physicalRate))입니다.")
        }
        if rate != wanted {
            if deviceRates.contains(wanted) {
                return L("Couldn't switch \(device). Another app may have exclusive control of it.",
                         "\(device)을(를) 전환하지 못했습니다. 다른 앱이 장치를 독점하고 있을 수 있습니다.")
            }
            return L("\(device) doesn't support \(formatRate(wanted)). Using the closest rate instead.",
                     "\(device)은(는) \(formatRate(wanted))를 지원하지 않아 가장 가까운 값을 사용합니다.")
        }
        if let expectedOutput {
            if expectedOutput.channels != deviceChannels {
                return L("The output channel count changed.", "출력 채널 수가 달라졌습니다.")
            }
            if expectedOutput.bits != deviceBits {
                return L("The device hasn’t confirmed \(expectedOutput.bits)-bit output.",
                         "장치의 \(expectedOutput.bits)비트 출력을 확인하지 못했습니다.")
            }
        }
        if manualRate != nil {
            return L("Couldn’t keep the current output depth at this rate.", "이 샘플레이트에서 현재 비트뎁스를 유지할 수 없습니다.")
        }
        if !matchBitDepth {
            return L("The current bit depth is below the source. Choose Smart or Track in the output profile.",
                     "장치 비트뎁스가 음원보다 낮습니다. 장치 프로필에서 스마트 또는 원본을 선택하세요.")
        }
        let bits = max(followedTrack?.bitDepth ?? 0, lastRequest?.depth ?? 0)
        return L("\(device) can't output \(bits)-bit at this rate.",
                 "\(device)은(는) 이 샘플레이트에서 \(bits)-bit 출력을 지원하지 않습니다.")
    }

    var profileSummary: String {
        if let manualRate { return L("Manual", "수동") + " · " + formatRate(manualRate) }
        guard autoSwitch else { return L("Off", "꺼짐") }
        switch profile.mode {
        case .monitor: return L("Monitor only", "표시만")
        case .fixed: return profile.fixedRate.map(formatRate) ?? L("Select a rate", "값 선택")
        case .follow:
            switch profile.depth {
            case .smart: return L("Smart · 24-bit", "스마트 · 24비트")
            case .track: return L("Track depth", "원본 비트뎁스")
            case .keep: return L("Keep depth", "비트뎁스 유지")
            }
        }
    }

    var menuBarRate: String {
        (physicalRate ?? deviceRate).map(formatRate) ?? "—"
    }

    // MARK: Actions

    /// The format the active source calls for, or nil if the device should be left alone.
    private func wantedFormat() -> OutputRequest? {
        guard canSwitch else { return nil }
        if let manualRate {
            guard deviceRates.contains(manualRate) else { return nil }
            return OutputRequest(rate: manualRate, depth: 0, minimum: 0, fixed: true)
        }
        guard isFollowingPlayback, let source = activeSource else { return nil }
        var rate: Double?
        var depth: Int?
        switch rule(for: source) {
        case .auto where source.kind == .music:
            rate = trackFormat?.sampleRate
            depth = trackFormat?.bitDepth
        case .auto:
            rate = stream(for: source)?.sampleRate ?? source.presetRate
        case .fixed(let value): rate = value
        case .ignore: return nil
        }
        let fixed = profile.mode == .fixed
        if fixed {
            guard let selected = profile.fixedRate, deviceRates.contains(selected) else { return nil }
            rate = selected
        }
        guard let rate else { return nil }
        return OutputRequest(rate: rate, depth: profile.depth.preferred(source: depth),
                             minimum: depth ?? 0, fixed: fixed)
    }

    /// Puts the output device into the format the active source calls for.
    func applyActive() {
        noteActiveStream()
        expectedOutput = nil
        lastRequest = wantedFormat()
        guard live else { return }
        guard let request = lastRequest, let deviceID, let deviceUID else {
            let allowRestore = canSwitch && profile.restore != .off && deviceUID != nil
            devices.cancelPending(protect: protectWork, idle: allowRestore && !isFollowingPlayback,
                                  restoreAfter: allowRestore ? profile.restore : .off)
            isSwitching = false
            devices.refresh()
            return
        }
        appLog.notice("""
            asking for \(Int(request.rate), privacy: .public) Hz for \(self.activeSourceID ?? "?", privacy: .public)\
            \(self.activeStream == nil ? "" : " (reported by the app)", privacy: .public)
            """)
        isSwitching = true
        restoreProblem = nil
        devices.match(request, on: deviceID, uid: deviceUID, restoreAfter: manualRate == nil ? profile.restore : .off, protect: protectWork)
    }

    func updateProfile(_ change: (inout DeviceProfile) -> Void) {
        guard !live || deviceUID != nil else { return }
        var next = profile
        change(&next)
        guard next != profile else { return }
        profile = next
        profiles.save(next, uid: deviceUID)
        restoreProblem = nil
        manualRate = nil
        if !reevaluate() { applyActive() }
    }

    /// A manual override applies only to this output session. Never edit the saved profile.
    func selectManual(_ rate: Double?) {
        if let rate {
            guard canSwitch, deviceUID != nil, deviceRates.contains(rate) else { return }
        }
        manualRate = rate
        applyActive()
    }

    func pin(_ source: Source?) {
        if let source, rule(for: source) == .ignore { return }
        pinnedID = source?.id
        if !reevaluate() { refreshRequest() }
    }

    func setRule(_ rule: SourceRule, for source: Source) {
        guard !live || deviceUID != nil else { return }
        if live {
            var names = UserDefaults.standard.dictionary(forKey: "sourceNames") as? [String: String] ?? [:]
            names[source.id] = source.name
            UserDefaults.standard.set(names, forKey: "sourceNames")
        }
        profile.rules[source.id] = rule.storage
        profiles.save(profile, uid: deviceUID)
        if !reevaluate() { refreshRequest() }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = L("Couldn't change the login item: \(error.localizedDescription)",
                        "로그인 항목을 바꾸지 못했습니다: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

extension AppState {
    enum SampleScene { case appleMusic, spotify, otherPlayer }

    /// Fixed sample data for screenshots.
    static func sample(_ scene: SampleScene) -> AppState {
        let state = AppState(live: false)
        state.isFollowingPlayback = true
        state.deviceUID = "preview"
        state.profile = DeviceProfile()
        state.deviceName = "USB DAC"
        state.deviceRates = [44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000]
        switch scene {
        case .appleMusic:
            state.activeSourceID = Source.music.id
            state.nowPlaying[Source.music.id] = NowPlaying(title: "Midnight Signal", artist: "The Samplers", isPlaying: true)
            state.trackFormat = TrackFormat(codec: "qlac", rendition: "Lossless", sampleRate: 96000, bitDepth: 24)
            state.deviceRate = 96000
            state.deviceBits = 24
        case .spotify:
            state.activeSourceID = Source.spotify.id
            state.nowPlaying[Source.spotify.id] = NowPlaying(title: "Paper Lanterns", artist: "The Samplers", isPlaying: true)
            state.expandedSourceID = Source.spotify.id
            state.deviceRate = 44100
            state.deviceBits = 24
        case .otherPlayer:
            // A player on "auto" whose media engine reported the stream it is playing.
            let players = ["kr.co.bugs.macOS", "com.apple.TV"].compactMap(Source.known(forAppBundle:))
            state.sources += players
            state.activeSourceID = "com.apple.TV"
            state.activeStream = StreamFormat(pid: 0, codec: "aac ", sampleRate: 48000)
            state.expandedSourceID = "com.apple.TV"
            state.deviceRate = 48000
            state.deviceBits = 24
        }
        state.physicalRate = state.deviceRate
        state.audibleApps = [state.sourceLabel]
        state.history = [OutputChange(device: "USB DAC", from: 48000, before: 24, to: state.deviceRate!, after: 24)]
        return state
    }
}
