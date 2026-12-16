import SwiftUI
import AppKit

/// The app's Settings window (⌘, / "Settings…" in the menu bar panel).
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Text("General") }
            ScrollSettingsPane().tabItem { Text("Scrolling") }
            AboutSettings().tabItem { Text("About") }
        }
        .frame(width: 640)
        .frame(minHeight: 420)
    }
}

// MARK: - Language

/// Prism's own UI language, independent of the system's (stored per app, like macOS's per-app language setting).
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "", en, es, ptBR = "pt-BR", fr, de, ru, it
    var id: String { rawValue }

    /// Each language is shown in its own name, as macOS does.
    var name: String {
        switch self {
        case .system: String(localized: "System default")
        case .en: "English"
        case .es: "Español"
        case .ptBR: "Português (Brasil)"
        case .fr: "Français"
        case .de: "Deutsch"
        case .ru: "Русский"
        case .it: "Italiano"
        }
    }

    static var current: AppLanguage {
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        guard let first = (domain["AppleLanguages"] as? [String])?.first else { return .system }
        return AppLanguage(rawValue: first) ?? .system
    }

    func apply() {
        if self == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([rawValue], forKey: "AppleLanguages") }
    }

    /// Quits and reopens Prism so the new language loads.
    @MainActor static func relaunch() {
        AppState.shared.flush()
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Panes

struct GeneralSettings: View {
    @Environment(AppState.self) private var state
    @State private var login = false
    @State private var language = AppLanguage.current
    @State private var languageChanged = false

    var body: some View {
        @Bindable var state = state
        ScrollView {
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    if state.needsInputPermission {
                        Card {
                            Button("Allow Input Monitoring for key effects") { state.requestPermissions() }.buttonStyle(.glassProminent)
                        }
                    }
                    Card("Startup") {
                        SwitchRow("Launch at login", isOn: $login)
                            .onChange(of: login) { _, v in state.launchAtLogin = v }
                    }
                    Card("Language") {
                        Picker("Language", selection: $language) {
                            ForEach(AppLanguage.allCases) { Text(verbatim: $0.name).tag($0) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 260, alignment: .leading)
                        .onChange(of: language) { _, l in
                            l.apply()
                            languageChanged = true
                        }
                        if languageChanged {
                            HStack {
                                Text("Relaunch Prism to apply the language.").font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                Button("Relaunch Now") { AppLanguage.relaunch() }.buttonStyle(.glassProminent)
                            }
                        }
                    }
                    Card("Studio effects") {
                        Picker("Frame rate", selection: $state.config.fps) {
                            Text("15 fps (lowest CPU)").tag(15); Text("30 fps").tag(30); Text("60 fps").tag(60)
                        }
                        .frame(maxWidth: 320, alignment: .leading)
                        Text("Static effects render once and then stop. Animated effects run one timer for all devices. Wireless devices update as fast as their receiver allows.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
        }
        .onAppear { login = state.launchAtLogin }
    }
}

struct ScrollSettingsPane: View {
    @Environment(AppState.self) private var state
    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    Text("Each mouse is set on its own. New mice start as REAL-NATURAL (software). Trackpads are never touched.")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if state.mice.isEmpty {
                        Card { Text("No mouse connected").foregroundStyle(.secondary) }
                    }
                    ForEach(state.mice) { WheelCard(mouse: $0, named: true) }
                    if state.needsScrollPermission {
                        Card {
                            Button("Open Accessibility Settings") { state.requestPermissions() }.buttonStyle(.glassProminent)
                        }
                    }
                }
                .padding(20)
            }
        }
    }
}

struct AboutSettings: View {
    var body: some View {
        ScrollView {
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    Card {
                        HStack(spacing: 14) {
                            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Prism").font(.title2.weight(.semibold))
                                Text(verbatim: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Card("Privacy") {
                        Text("Prism has no network code: no analytics, no crash reporting, no update checks. Settings are one JSON file on this Mac.")
                            .font(.callout)
                        Button("Show settings file") { NSWorkspace.shared.activateFileViewerSelecting([ConfigStore.url]) }
                            .buttonStyle(.glass)
                    }
                    Card("Credits") {
                        Text("USB protocol and device data: librazermacos / razer-macos (GPL-2.0), based on OpenRazer. Scroll reversal approach: Scroll Reverser by Nick Moore (Apache-2.0). Prism is distributed under GPL-2.0.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
        }
    }
}
