import SwiftUI

/// Edits the current output only. The global switch remains reachable in both tabs.
struct ProfileView: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var mode: Binding<DeviceProfile.Mode> {
        Binding(get: { state.profile.mode }, set: { choice in
            state.updateProfile {
                $0.mode = choice
                if choice == .fixed && $0.fixedRate == nil {
                    $0.fixedRate = state.deviceRates.first { $0 == state.deviceRate } ?? state.deviceRates.first
                }
            }
        })
    }

    private var depthHint: String {
        switch state.profile.depth {
        case .smart:
            return L("Prefer 24-bit for 16- and 24-bit tracks. Keeps higher precision when reported.",
                     "16·24비트 곡은 24비트를 우선해 전환을 줄입니다. 더 높은 비트뎁스는 유지합니다.")
        case .track:
            return L("Use the track’s depth when known. For presets, prefer 24-bit.",
                     "곡이 알려 준 비트뎁스를 따릅니다. 앱별 지정 값에는 24비트를 우선합니다.")
        case .keep:
            return L("Keep the device’s current depth when changing rates.",
                     "샘플레이트를 바꿀 때 장치의 현재 비트뎁스를 유지합니다.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "hifispeaker.fill").foregroundStyle(Theme.good(scheme))
                Text(state.deviceName ?? L("No output device", "출력 장치 없음"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                if state.deviceUID != nil {
                    Text(L("Saved per device", "이 장치에만 저장")).font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            if state.deviceUID == nil {
                hint(L("Waiting for an identifiable output device.", "출력 장치 정보를 기다리고 있습니다."))
            } else {
                SegmentedPicker(options: [(.follow, L("Follow apps", "앱 따라가기")),
                                          (.fixed, L("Fixed rate", "고정 출력")),
                                          (.monitor, L("Monitor only", "표시만"))],
                                selection: mode)
                if state.profile.mode == .monitor {
                    hint(L("Show playback information and leave this device unchanged.",
                           "재생 정보만 표시합니다. 이 장치의 출력 설정은 변경하지 않습니다."))
                } else {
                    if state.profile.mode == .fixed { fixedRates }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Bit depth", "비트뎁스"))
                        SegmentedPicker(options: [(.smart, L("Smart", "스마트")),
                                                  (.track, L("Track", "원본")),
                                                  (.keep, L("Keep", "유지"))],
                                        selection: Binding(get: { state.profile.depth }, set: { choice in
                                            state.updateProfile { $0.depth = choice }
                                        }))
                        hint(depthHint)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Restore after silence", "재생 종료 후 원래 포맷 복구"))
                        SegmentedPicker(options: [(.off, L("Off", "끔")), (.short, L("10 s", "10초")),
                                                  (.normal, L("30 s", "30초")), (.long, L("60 s", "60초"))],
                                        selection: Binding(get: { state.profile.restore }, set: { choice in
                                            state.updateProfile { $0.restore = choice }
                                        }))
                        if state.profile.restore != .off {
                            hint(L("Waits until no app is using this output. Manual changes take priority.",
                                   "이 장치를 쓰는 앱이 없을 때만 복구합니다. 직접 바꾼 설정은 유지합니다."))
                        }
                    }
                }
            }
        }
        .font(.system(size: 12, weight: .medium))
    }

    private var fixedRates: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Playback rate (kHz)", "재생 중 고정값 (kHz)"))
            let rates = state.deviceRates
            if !rates.contains(state.profile.fixedRate ?? 0) {
                hint(L("Choose a supported rate to enable switching.", "장치가 지원하는 값을 고르면 전환됩니다."))
            }
            ForEach(Array(stride(from: 0, to: rates.count, by: 6)), id: \.self) { offset in
                HStack(spacing: 4) {
                    ForEach(offset..<offset + 6, id: \.self) { i in
                        if i < rates.count {
                            let selected = state.profile.fixedRate == rates[i]
                            Button {
                                state.updateProfile { $0.fixedRate = rates[i] }
                            } label: {
                                Text(rateNumber(rates[i])).monospacedDigit().font(.system(size: 11))
                                    .foregroundStyle(selected ? Theme.onStatus(scheme) : Color.primary)
                                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 6)
                                        .fill(selected ? Theme.good(scheme) : Color.primary.opacity(0.07)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
