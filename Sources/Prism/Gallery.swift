import SwiftUI
import AppKit

/// Profiles from razerchroma.gallery, the community index of Synapse lighting profiles shared on r/ChromaProfiles,
/// browsed and imported natively in the main window. The gallery loads when its page is first opened; previews
/// load as cards scroll into view. Nothing runs while the page isn't shown, and nothing is kept once the window closes.

// MARK: - Data

struct GalleryProfile: Identifiable, Hashable {
    let id: String
    let name: String
    let maker: String
    let post: URL?
    let preview: URL?
    let download: URL?
    let devices: [String]
    let effects: [String]
    /// Synapse version the profile was made with, when the gallery says.
    let synapse: Int?
}

enum GallerySource {
    static let site = URL(string: "https://razerchroma.gallery/")!

    /// Every profile the gallery publishes, found the way a search engine finds them: the sitemap named in
    /// robots.txt lists every page. Listing pages are read first (each holds many profiles); a profile that
    /// no listing page shows is read from its own page.
    static func load(_ session: URLSession) async throws -> [GalleryProfile] {
        let urls = try await sitemap(session)
        guard !urls.isEmpty else { throw URLError(.cannotParseResponse) }
        let isProfile = { (u: URL) in u.pathComponents.contains("profile") }
        let wanted = urls.filter(isProfile).map(\.lastPathComponent)

        var found: [String: GalleryProfile] = [:], order: [String] = []
        func add(_ list: [GalleryProfile]) {
            for p in list where found[p.id] == nil { found[p.id] = p; order.append(p.id) }
        }
        let listings = urls.filter { !isProfile($0) }
        for batch in try await pages(listings, session) { add(batch) }
        let missing = wanted.filter { found[$0] == nil }
        if !missing.isEmpty {
            let pages = missing.compactMap { id in urls.first { isProfile($0) && $0.lastPathComponent == id } }
            for batch in try await self.pages(pages, session) { add(batch) }
        }
        return order.compactMap { found[$0] }
    }

    /// Page URLs from the sitemap(s) robots.txt names, or /sitemap.xml. Sitemap indexes are followed.
    private static func sitemap(_ session: URLSession) async throws -> [URL] {
        let robots = (try? await text(site.appendingPathComponent("robots.txt"), session)) ?? ""
        var maps = robots.split(whereSeparator: \.isNewline).compactMap { line -> URL? in
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.lowercased().hasPrefix("sitemap:") else { return nil }
            return URL(string: l.dropFirst(8).trimmingCharacters(in: .whitespaces))
        }
        if maps.isEmpty { maps = [site.appendingPathComponent("sitemap.xml")] }
        var pages: [URL] = [], seen = Set<URL>()
        var depth = 0
        while !maps.isEmpty && depth < 3 {
            var next: [URL] = []
            for m in maps where seen.insert(m).inserted {
                let xml = try await text(m, session) as NSString
                let isIndex = xml.range(of: "<sitemapindex").location != NSNotFound
                for r in loc.matches(in: xml as String, range: NSRange(location: 0, length: xml.length)) {
                    guard let u = URL(string: decode(xml.substring(with: r.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)),
                          u.host() == site.host() else { continue }
                    if isIndex { next.append(u) } else { pages.append(u) }
                }
            }
            maps = next; depth += 1
        }
        return pages
    }

    /// Reads pages a few at a time and returns the profiles on each, in page order.
    private static func pages(_ urls: [URL], _ session: URLSession) async throws -> [[GalleryProfile]] {
        var out = [[GalleryProfile]](repeating: [], count: urls.count)
        var failures = 0
        try await withThrowingTaskGroup(of: (Int, [GalleryProfile]?).self) { group in
            var next = 0
            func start() {
                guard next < urls.count else { return }
                let i = next, u = urls[i]; next += 1
                group.addTask {
                    guard let html = try? await text(u, session) else { return (i, nil) }
                    return (i, parse(html, page: u))
                }
            }
            for _ in 0..<6 { start() }
            while let (i, list) = try await group.next() {
                if let list { out[i] = list } else { failures += 1 }
                start()
            }
        }
        if failures == urls.count && !urls.isEmpty { throw URLError(.cannotConnectToHost) }
        return out
    }

    private static func text(_ url: URL, _ session: URLSession) async throws -> String {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return String(decoding: data, as: UTF8.self)
    }

    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators]) }
    private static let loc = regex(#"<loc>(.*?)</loc>"#)
    /// A profile card on a listing page.
    private static let card = regex(#"<article class="profile[^"]*" data-profile-id="([^"]+)">(.*?)</article>"#)
    /// The profile shown on its own page.
    private static let main = regex(#"<article class="profile-main"[^>]*>(.*?)</article>"#)
    private static let name = regex(#"(?:class="profile-name">|<h1>)([^<]*)<"#)
    private static let maker = regex(#"class="maker[^"]*"[^>]*>([^<]*)<"#)
    private static let post = regex(#"(?:class="info-title" href="|class="profile-post-title">\s*<a href=")([^"]+)""#)
    private static let preview = regex(#"<img src="([^"]+)" data-testid="colour-preview""#)
    private static let download = regex(#"class="icon-button download-link" href="([^"]+)""#)
    private static let synapse = regex(#"Synapse <!-- -->(\d+)"#)
    private static let frame = regex(#"<div class="tags-frame( devices)?">((?:<div>[^<]*</div>)*)</div>"#)
    private static let tag = regex(#"<div>([^<]*)</div>"#)

    /// The profiles in a page's HTML: listing cards, or the profile a profile page is about.
    static func parse(_ html: String, page: URL? = nil) -> [GalleryProfile] {
        let ns = html as NSString
        let all = NSRange(location: 0, length: ns.length)
        var out = card.matches(in: html, range: all).compactMap { m in
            profile(id: ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2)))
        }
        if let m = main.firstMatch(in: html, range: all), let id = page?.lastPathComponent,
           let p = profile(id: id, ns.substring(with: m.range(at: 1))) {
            out.insert(p, at: 0)
        }
        return out
    }

    private static func profile(id: String, _ body: String) -> GalleryProfile? {
        let b = body as NSString
        func first(_ re: NSRegularExpression) -> String? {
            guard let r = re.firstMatch(in: body, range: NSRange(location: 0, length: b.length)) else { return nil }
            return decode(b.substring(with: r.range(at: 1)))
        }
        func link(_ re: NSRegularExpression) -> URL? { first(re).flatMap { URL(string: $0, relativeTo: site)?.absoluteURL } }
        var devices: [String] = [], effects: [String] = []
        for f in frame.matches(in: body, range: NSRange(location: 0, length: b.length)) {
            let inner = b.substring(with: f.range(at: 2)), i = inner as NSString
            let tags = tag.matches(in: inner, range: NSRange(location: 0, length: i.length)).map { decode(i.substring(with: $0.range(at: 1))) }
            if f.range(at: 1).location != NSNotFound { devices += tags } else { effects += tags }
        }
        guard let title = first(name)?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return nil }
        return GalleryProfile(id: id, name: title, maker: first(maker) ?? "", post: link(post), preview: link(preview),
                              download: link(download), devices: devices, effects: effects,
                              synapse: first(synapse).flatMap { Int($0) })
    }

    private static let entity = regex(#"&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);"#)
    private static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let ns = s as NSString
        var out = "", last = 0
        for m in entity.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let e = ns.substring(with: m.range(at: 1))
            switch e {
            case "amp": out += "&"
            case "lt": out += "<"
            case "gt": out += ">"
            case "quot": out += "\""
            case "apos": out += "'"
            default:
                let n = e.hasPrefix("#x") ? UInt32(e.dropFirst(2), radix: 16) : UInt32(e.dropFirst())
                if let n, let u = Unicode.Scalar(n) { out.unicodeScalars.append(u) }
            }
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    /// A Google Drive file link, as the gallery's download buttons use, turned into its direct download URL.
    static func downloadURL(_ url: URL) -> URL? {
        guard let host = url.host()?.lowercased() else { return nil }
        let parts = url.pathComponents
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        var id: String?
        if host == "drive.google.com" || host == "docs.google.com" {
            if parts.contains("uc") || parts.last == "open" { id = query.first { $0.name == "id" }?.value }
            else if parts.contains("file"), let i = parts.firstIndex(of: "d"), i + 1 < parts.count { id = parts[i + 1] }
        } else if host == "drive.usercontent.google.com" {
            id = query.first { $0.name == "id" }?.value
        }
        guard let id, !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return URL(string: "https://drive.usercontent.google.com/download?id=\(id)&export=download")
    }
}

// MARK: - Model

@MainActor @Observable
final class GalleryModel {
    /// No cookies or disk cache; previews stay in memory only while the window is open.
    let session = URLSession(configuration: .ephemeral)
    var profiles: [GalleryProfile] = []
    var loading = false
    var failed = false
    var query = ""
    /// 0 = every Synapse version.
    var version = 0
    var mineOnly = false
    var importing: Set<String> = []
    var imported: [String: UUID] = [:]
    /// Per card: what happened on import (layers left out, or why it failed).
    var notes: [String: String] = [:]

    deinit { session.invalidateAndCancel() }

    func load() async {
        guard !loading else { return }
        loading = true; failed = false
        defer { loading = false }
        do { profiles = try await GallerySource.load(session) } catch { failed = true }
    }

    func shown(myDevices: [String]) -> [GalleryProfile] {
        let mine = Set(myDevices.map(Self.key))
        let q = query.trimmingCharacters(in: .whitespaces)
        return profiles.filter { p in
            (version == 0 || p.synapse == version)
                && (!mineOnly || p.devices.contains { mine.contains(Self.key($0)) })
                && (q.isEmpty || p.name.localizedCaseInsensitiveContains(q) || p.maker.localizedCaseInsensitiveContains(q)
                    || p.devices.contains { $0.localizedCaseInsensitiveContains(q) } || p.effects.contains { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    /// "Razer Orochi V2 (Receiver)" and "OROCHI V2" are the same device.
    private static func key(_ name: String) -> String {
        var s = name.lowercased()
        if let r = s.range(of: " (") { s = String(s[..<r.lowerBound]) }
        if s.hasPrefix("razer ") { s.removeFirst(6) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    func importProfile(_ p: GalleryProfile) async {
        guard let url = p.download.flatMap(GallerySource.downloadURL), !importing.contains(p.id) else { return }
        importing.insert(p.id)
        defer { importing.remove(p.id) }
        notes[p.id] = nil
        do {
            let (data, response) = try await session.data(from: url)
            let http = response as? HTTPURLResponse
            // Drive answers an unavailable file with a web page, not the file.
            guard http?.statusCode == 200, data.count < 16 << 20, !(http?.mimeType ?? "").contains("html") else {
                throw SynapseImport.Failure.notSynapse
            }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let file = dir.appendingPathComponent("Effect.ChromaEffects")
            try data.write(to: file)
            let r = try AppState.shared.importSynapse(file)
            imported[p.id] = r.id
            if !r.skipped.isEmpty {
                notes[p.id] = String(format: String(localized: "Prism has no equivalent for these Synapse layers: %@."),
                                     r.skipped.formatted(.list(type: .and)))
            }
        } catch SynapseImport.Failure.nothingToShow {
            notes[p.id] = String(localized: "None of this effect's layers have an equivalent in Prism.")
        } catch SynapseImport.Failure.notSynapse {
            notes[p.id] = String(localized: "The download isn't a Synapse effect Prism can read. Some profiles are shared in other formats.")
        } catch {
            notes[p.id] = error.localizedDescription
        }
    }
}

// MARK: - Views

struct GalleryView: View {
    @Environment(AppState.self) private var state
    /// Owned by the main window, so it survives switching pages.
    @Bindable var model: GalleryModel

    var body: some View {
        let shown = model.shown(myDevices: state.devices.map(\.spec.name))
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Search", text: $model.query)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 280)
                Picker("Synapse", selection: $model.version) {
                    Text("All").tag(0)
                    // Whatever versions the gallery has, newest first.
                    ForEach(Set(model.profiles.compactMap(\.synapse)).sorted(by: >), id: \.self) { v in
                        Text(verbatim: "Synapse \(v)").tag(v)
                    }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                Toggle("Only my devices", isOn: $model.mineOnly).toggleStyle(.checkbox)
                Spacer()
                if !model.profiles.isEmpty {
                    Text(String(format: String(localized: "%d profiles"), shown.count)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            content(shown)
            Divider()
            HStack {
                Text("Profiles from razerchroma.gallery, shared by their makers on r/ChromaProfiles.")
                Spacer()
                Button("Open razerchroma.gallery") { NSWorkspace.shared.open(GallerySource.site) }.buttonStyle(.link)
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 18).padding(.vertical, 8)
        }
        .navigationTitle("Chroma Gallery")
        .toolbar(removing: .title)
        .task { if model.profiles.isEmpty { await model.load() } }
    }

    @ViewBuilder private func content(_ shown: [GalleryProfile]) -> some View {
        if model.loading && model.profiles.isEmpty {
            ProgressView { Text("Loading profiles…") }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.failed && model.profiles.isEmpty {
            VStack(spacing: 10) {
                Text("Can't load the gallery").font(.headline)
                Button("Try Again") { Task { await model.load() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if shown.isEmpty {
            Text("No profiles match.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                    ForEach(shown) { p in GalleryCard(profile: p, model: model) }
                }
                .padding(18)
            }
        }
    }
}

private struct GalleryCard: View {
    let profile: GalleryProfile
    let model: GalleryModel

    var body: some View {
        let p = profile
        VStack(alignment: .leading, spacing: 8) {
            GalleryPreview(url: p.preview, session: model.session)
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: p.name).font(.headline).lineLimit(1)
                Spacer()
                if let v = p.synapse { Text(verbatim: "Synapse \(v)").font(.caption).foregroundStyle(.secondary) }
            }
            if !p.maker.isEmpty {
                Text(String(format: String(localized: "by %@"), p.maker)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if !p.devices.isEmpty {
                Text(verbatim: p.devices.joined(separator: " · ")).font(.caption).lineLimit(2)
            }
            if !p.effects.isEmpty { effects(p.effects) }
            if let note = model.notes[p.id] {
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                if let id = model.imported[p.id] {
                    Button("Open in Studio") { AppState.shared.studioRoute = .effect(id) }
                    .buttonStyle(.glassProminent)
                    Text("Added to the Studio").font(.caption).foregroundStyle(.secondary)
                } else if model.importing.contains(p.id) {
                    ProgressView().controlSize(.small)
                    Text("Importing…").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Import") { Task { await model.importProfile(p) } }
                        .buttonStyle(.glassProminent)
                        .disabled(p.download == nil)
                }
                Spacer()
                if let post = p.post {
                    Button("Reddit Post") { NSWorkspace.shared.open(post) }.buttonStyle(.glass)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    /// Effect tags; ones Prism has no equivalent for are dimmed.
    private func effects(_ tags: [String]) -> some View {
        var line = Text(verbatim: "")
        for (i, t) in tags.enumerated() {
            if i > 0 { line = line + Text(verbatim: " · ").foregroundStyle(.secondary) }
            line = line + Text(verbatim: t).foregroundStyle(SynapseImport.supports(t) ? Color.primary : Color.secondary.opacity(0.6))
        }
        return line.font(.caption).lineLimit(2)
            .help("Dimmed effects have no equivalent in Prism and are left out on import.")
    }
}

/// A profile's keyboard preview (an SVG the gallery draws from the profile's colours).
private struct GalleryPreview: View {
    let url: URL?
    let session: URLSession
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.07))
            if let image { Image(nsImage: image).resizable().scaledToFit() }
        }
        .aspectRatio(630.0 / 220.0, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 10))
        .task(id: url) {
            guard image == nil, let url, let (data, _) = try? await session.data(from: url) else { return }
            image = NSImage(data: data)
        }
    }
}
