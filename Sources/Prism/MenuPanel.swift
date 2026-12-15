import SwiftUI

struct BatteryBadge: View {
    let status: DeviceStatus?
    var body: some View {
        if let s = status, s.battery >= 0 {
            Text(verbatim: s.charging ? String(format: String(localized: "%d%% charging"), s.battery) : "\(s.battery)%").monospacedDigit()
            .foregroundStyle(s.battery < 20 && !s.charging ? .red : .secondary)
            .font(.caption)
        }
    }
}

/// Shown while another app holds the devices exclusively and overrides Prism's lighting.
struct ConflictBanner: View {
    @Environment(AppState.self) private var state
    let name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: String(format: String(localized: "%@ is controlling your Razer devices and overrides Prism's lighting."), name))
                .font(.callout)
                .foregroundStyle(.orange)
            Button(String(format: String(localized: "Quit %@"), name)) { state.quitConflictingApp() }
                .buttonStyle(.glassProminent)
                .tint(.orange)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.15)), in: .rect(cornerRadius: 14))
    }
}

/// Label on the left, switch pinned to the trailing edge, so stacked switches line up.
struct SwitchRow: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    init(_ title: LocalizedStringKey, isOn: Binding<Bool>) { self.title = title; _isOn = isOn }
    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
        }
    }
}
