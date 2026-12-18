import SwiftUI

struct ManualView: View {
    @ObservedObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L("Set rate now", "지금 출력 전환"), systemImage: "slider.horizontal.3")
                    .fontWeight(.medium)
                Spacer()
                Text("kHz").foregroundStyle(.secondary)
            }
            if state.deviceUID == nil || state.deviceRates.isEmpty {
                hint(L("No supported rates reported.", "장치가 지원하는 샘플레이트를 확인할 수 없습니다."))
            } else if !state.protected && !state.canSwitch {
                hint(L("Enable global switching and choose Follow or Fixed in Profile.",
                       "전체 자동 전환을 켜고 장치에서 앱 따라가기 또는 고정 출력을 선택하세요."))
            } else if state.canSwitch {
                let rates = state.deviceRates
                ForEach(Array(stride(from: 0, to: rates.count, by: 4)), id: \.self) { i in
                    HStack(spacing: 6) {
                        ForEach(i..<i + 4, id: \.self) { j in
                            if j < rates.count {
                                let rate = rates[j]
                                let selected = rate == state.manualRate
                                Button { state.selectManual(rate) } label: {
                                    Text(rateNumber(rate))
                                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                                        .foregroundStyle(selected ? Theme.onStatus(scheme) : Color.primary)
                                        .background(selected ? Theme.good(scheme) : Color.primary.opacity(0.07),
                                                    in: RoundedRectangle(cornerRadius: 7))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(formatRate(rate))
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                    }
                }
                hint(L("Applies immediately, even when paused. Keeps the current bit depth. Changing outputs ends manual mode.",
                       "재생 중이 아니어도 바로 전환하며 비트뎁스는 유지합니다. 출력 장치를 바꾸면 수동 모드가 끝납니다."))
                if state.manualRate != nil {
                    Button(L("Resume automatic switching", "자동 전환으로 돌아가기")) { state.selectManual(nil) }
                        .buttonStyle(.plain).foregroundStyle(Theme.good(scheme))
                }
            }
        }
        .font(.system(size: 12))
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
