import Sparkle
import SwiftUI

/// The framework validates both the feed and the archive against the key in Info.plist.
/// No updater, prompts or network access for previews, self-tests and unbundled builds.
@MainActor
final class Updates: ObservableObject {
    private let controller: SPUStandardUpdaterController?
    @Published private(set) var automatic = false
    @Published private(set) var install = false
    @Published private(set) var available = false

    init(live: Bool) {
        guard live, Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        do {
            try controller.updater.start()
            appLog.notice("Signed update service ready")
            automatic = controller.updater.automaticallyChecksForUpdates
            install = controller.updater.automaticallyDownloadsUpdates
            controller.updater.publisher(for: \.canCheckForUpdates)
                .receive(on: DispatchQueue.main).assign(to: &$available)
        } catch {
            appLog.error("Update service failed to start: \(error.localizedDescription, privacy: .public)")
        }
    }

    func setAutomatic(_ flag: Bool) {
        guard let updater = controller?.updater else { return }
        if !flag { setInstall(false) }
        updater.automaticallyChecksForUpdates = flag
        automatic = updater.automaticallyChecksForUpdates
    }

    func setInstall(_ flag: Bool) {
        guard let updater = controller?.updater, !flag || automatic else { return }
        updater.automaticallyDownloadsUpdates = flag
        install = updater.automaticallyDownloadsUpdates
    }

    func check() {
        guard let controller, controller.updater.canCheckForUpdates else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

struct UpdateSettings: View {
    @ObservedObject var updates: Updates
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L("Updates", "업데이트")).fontWeight(.semibold)
                Spacer()
                Button(L("Check now", "지금 확인")) { updates.check() }
                    .buttonStyle(.plain).foregroundStyle(Theme.good(scheme)).disabled(!updates.available)
            }
            Toggle(L("Check GitHub automatically", "GitHub에서 자동 확인"),
                   isOn: Binding(get: { updates.automatic }, set: updates.setAutomatic))
            if updates.automatic {
                Toggle(L("Download and install automatically", "자동 다운로드 및 설치"),
                       isOn: Binding(get: { updates.install }, set: updates.setInstall))
            }
            Text(L("Sparkle checks signed updates on GitHub. No listening data is sent.",
                   "Sparkle이 GitHub에서 업데이트 서명을 확인합니다. 재생 정보는 전송하지 않습니다."))
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
        .toggleStyle(PillToggleStyle(tint: Theme.good(scheme)))
    }
}
