import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Route: Hashable {
    case effect(UUID), device(UInt32), gallery
}

/// The app window: devices first, then the Studio (layered effects across devices, like Chroma Studio).
struct MainView: View {
    @Environment(AppState.self) private var state
    @State private var route: Route?
    @State private var importing = false
    @State private var importAlert: (title: String, message: String)?
    /// Kept while the window is open, so going back to the gallery doesn't load it again.
    @State private var gallery = GalleryModel()

    var body: some View {
        NavigationSplitView {
            List(selection: $route) {
                Section("Devices") {
                    if state.devices.isEmpty { Text("None connected").foregroundStyle(.secondary) }
                    ForEach(state.devices) { d in
                        Text(d.spec.name).tag(Route.device(d.location))
                    }
                }
                Section("Studio") {
                    ForEach(state.config.effects) { e in
                        let active = state.config.active?.id == e.id
                        HStack {
                            Text(e.name)
                            Spacer()
                            if active { Text("Active").font(.caption).foregroundStyle(.secondary) }
                        }
                        .tag(Route.effect(e.id))
                        .contextMenu {
                            Button("Use This Effect") { state.config.activeEffect = e.id }
                            Button("Duplicate") { if let id = state.duplicate(e.id) { route = .effect(id) } }
                            Divider()
                            Button("Delete", role: .destructive) { state.delete(e.id); route = nil }
                        }
                    }
                }
                Section("Gallery") {
                    Text("Chroma Gallery").tag(Route.gallery)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            // Drop a Synapse export on the sidebar to import it.
            .dropDestination(for: URL.self) { urls, _ in
                for u in urls { importSynapse(u) }
                return !urls.isEmpty
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: SynapseImportTypes.all, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { for u in urls { importSynapse(u) } }
            }
            .alert(importAlert?.title ?? "", isPresented: Binding(get: { importAlert != nil }, set: { if !$0 { importAlert = nil } })) {
            } message: {
                Text(importAlert?.message ?? "")
            }
            .toolbar {
                ToolbarItem {
                    Button { route = .effect(state.newEffect()) } label: { Label("New Effect", systemImage: "plus") }
                        .help("New Effect")
                }
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    Menu {
                        Button("Import Synapse Effect…") { importing = true }
                        Button("Browse Chroma Gallery…") { route = .gallery }
                    } label: { Label("Import", systemImage: "square.and.arrow.down") }
                        // An icon-only glass circle like the buttons beside it.
                        .menuIndicator(.hidden)
                        .help("Import")
                }
                // Separate glass for each button, not one shared pill.
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    Button { SettingsWindow.show() } label: { Label("Settings…", systemImage: "gearshape") }
                        .help("Settings…")
                }
            }
        } detail: {
            VStack(spacing: 0) {
                if let c = state.conflict { ConflictBanner(name: c.name).padding([.horizontal, .top], 18) }
                detail
            }
        }
        .frame(minWidth: 900, minHeight: 620)
        .onAppear {
            if let r = state.studioRoute { route = r; state.studioRoute = nil }
            else if route == nil {
                if let d = state.devices.first { route = .device(d.location) }
                else if let id = state.config.active?.id { route = .effect(id) }
            }
        }
        .onChange(of: state.studioRoute) { _, r in
            if let r { route = r; state.studioRoute = nil }
        }
    }

    private func importSynapse(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let r = try state.importSynapse(url)
            route = .effect(r.id)
            if !r.skipped.isEmpty {
                importAlert = (String(localized: "Some layers were left out"),
                               String(format: String(localized: "Prism has no equivalent for these Synapse layers: %@."),
                                      r.skipped.formatted(.list(type: .and))))
            }
        } catch SynapseImport.Failure.nothingToShow {
            importAlert = (String(localized: "Nothing to import"),
                           String(localized: "None of this effect's layers have an equivalent in Prism."))
        } catch {
            importAlert = (String(localized: "Can't import this file"),
                           String(localized: "Prism imports Chroma Studio effects exported from Synapse 3 or Synapse 4 (.ChromaEffects files)."))
        }
    }

    @ViewBuilder private var detail: some View {
            switch route {
            case .effect(let id): EffectEditor(effectID: id).id(id)
            case .gallery: GalleryView(model: gallery)
            case .device(let loc):
                if let d = state.devices.first(where: { $0.location == loc }) { DeviceView(device: d).id(loc) }
                else { Text("Device disconnected").foregroundStyle(.secondary) }
            case nil: Text("Pick a device or an effect").foregroundStyle(.secondary)
            }
    }
}

/// Files the Studio's import accepts: Synapse's .ChromaEffects, and the XML or JSON inside one.
enum SynapseImportTypes {
    static let all: [UTType] = [UTType(filenameExtension: "ChromaEffects", conformingTo: .data), .json, .xml].compactMap { $0 }
}

/// Glass card used across the studio pages.
/// A row with its title in a fixed-width first column, so the controls of every row in a card start at the same place.
struct FieldRow<Control: View>: View {
    let title: Text
    @ViewBuilder var control: Control
    init(_ title: LocalizedStringKey, @ViewBuilder control: () -> Control) { self.title = Text(title); self.control = control() }
    var body: some View {
        HStack {
            title.lineLimit(1).minimumScaleFactor(0.75).frame(width: 140, alignment: .leading)
            control.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct Card<Content: View>: View {
    let title: Text?
    @ViewBuilder var content: Content
    init(_ title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) { self.title = title.map { Text($0) }; self.content = content() }
    /// Title that is already localized (or a user-given name).
    init(verbatim title: String, @ViewBuilder content: () -> Content) { self.title = Text(verbatim: title); self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { title.font(.headline) }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}
