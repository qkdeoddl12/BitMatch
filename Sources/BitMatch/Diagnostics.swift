import SwiftUI

enum WorkProtection {
    case unavailable, input, studio, meeting

    static func reason(bundle: String) -> Self? {
        let id = bundle.lowercased()
        func matches(_ names: [String]) -> Bool {
            names.contains { id == $0 || id.hasPrefix($0 + ".") }
        }
        if matches(["com.apple.logic10", "com.apple.garageband10", "com.ableton.live",
                    "com.avid.protools", "com.cockos.reaper", "com.apple.finalcut",
                    "com.blackmagic-design.davinciresolve", "com.obsproject.obs-studio"]) { return .studio }
        if matches(["us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.facetime",
                    "com.cisco.webexmeetingsapp"]) { return .meeting }
        return nil
    }

    var message: String {
        switch self {
        case .input: return L("Switching paused while audio input is active.", "오디오 입력 사용 중에는 전환을 멈춥니다.")
        case .studio: return L("Switching paused for production audio.", "제작 앱이 오디오를 사용 중이라 전환을 멈췄습니다.")
        case .meeting: return L("Switching paused for call audio.", "통화 앱이 오디오를 사용 중이라 전환을 멈췄습니다.")
        case .unavailable: return L("Paused until audio activity is known.", "오디오 사용 상태를 확인할 때까지 전환을 멈춥니다.")
        }
    }
}

struct OutputChange: Identifiable {
    let id = UUID()
    let date = Date()
    let device: String
    let from: Double
    let before: Int
    let to: Double
    let after: Int
}

struct DiagnosticsView: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(L("Protect recording and calls", "녹음·작업·통화 보호"), isOn: $state.protectWork)
                .toggleStyle(PillToggleStyle(tint: Theme.good(scheme)))
            Group {
                row(L("Source data", "정보 출처"), state.formatOrigin)
                row(L("System rate", "시스템 설정"), state.deviceRate.map(formatRate) ?? "—")
                row(L("Hardware rate", "실제 출력"), state.physicalRate.map(formatRate) ?? "—")
                row(L("Playing", "재생 중"), state.audibleApps.isEmpty ? "—" : state.audibleApps.joined(separator: ", "))
            }
            Text(state.qualityNote)
                .font(.system(size: 11.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Text(L("Output changes", "출력 변경 기록")).fontWeight(.semibold)
                Spacer()
                if !state.history.isEmpty {
                    Button(L("Clear", "지우기")) { state.clearHistory() }.buttonStyle(.plain)
                }
            }
            if state.history.isEmpty {
                Text(L("Kept in memory until quit, up to 20.", "종료 전까지 최근 20건을 메모리에 보관합니다."))
                    .foregroundStyle(.secondary)
            } else if state.history.count <= 3 {
                changes
            } else {
                ScrollView { changes }.frame(height: 70)
            }
        }.font(.system(size: 12))
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.secondary).fixedSize()
            Spacer()
            Text(value).lineLimit(1).help(value).monospacedDigit()
        }
    }

    private var changes: some View {
        VStack(spacing: 6) {
            ForEach(state.history) { item in
                HStack {
                    Text(item.date, format: .dateTime.hour().minute().second()).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(rateNumber(item.from))/\(item.before) → \(rateNumber(item.to))/\(item.after) kHz/bit")
                }.help(item.device).monospacedDigit().font(.system(size: 11))
            }
        }
    }
}
