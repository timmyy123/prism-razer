import Foundation
import Compression

/// Reads Chroma Studio effects exported from Razer Synapse into Studio effects.
///
/// Synapse 3 exports a `.ChromaEffects` zip holding one XML file; Synapse 4 exports `.ChromaEffects` as JSON.
/// Every region of a Synapse layer becomes a Prism layer limited to the same keys; a static layer split into
/// several coloured regions becomes one painted layer. Keys are matched by their position on the keyboard's
/// LED matrix, so an effect made for another Razer keyboard lands on the same keys of yours.
enum SynapseImport {
    struct Imported {
        var effects: [Effect]
        /// Synapse layer types Prism has no equivalent for (for example audio meters).
        var skipped: [String]
    }

    enum Failure: Error { case notSynapse, nothingToShow }

    /// Reads a Synapse export. `layouts` are the connected devices' layouts, so key selections land on them.
    static func read(_ url: URL, layouts: [Layout]) throws -> Imported {
        var data = try Data(contentsOf: url)
        // A zip: Synapse 3's own format, or a .ChromaEffects someone zipped up again.
        for _ in 0..<2 where data.starts(with: [0x50, 0x4B]) { guard let inner = unzip(data) else { throw Failure.notSynapse }; data = inner }
        let sources: [(name: String, layers: [SourceLayer])]
        if let s3 = synapse3(data) { sources = [s3] }
        else if let s4 = synapse4(data) { sources = s4 }
        else { throw Failure.notSynapse }

        var out = Imported(effects: [], skipped: [])
        for src in sources {
            var targets = layouts
            for l in src.layers { for r in l.regions { for s in r.spots { if let lay = s.layout, !targets.contains(where: { $0.id == lay.id }) { targets.append(lay) } } } }
            let allSpots = src.layers.flatMap { $0.regions.flatMap(\.spots) }
            // Devices the file never mentions are left whole: an effect for a keyboard also lights your mouse.
            let mentioned = Set(targets.filter { !cells(allSpots, $0).isEmpty }.map(\.id))
            var layers: [Layer] = []
            for sl in src.layers {
                guard let kind = kind(sl.type) else {
                    let name = sl.type.prefix(1).uppercased() + sl.type.dropFirst()
                    if !out.skipped.contains(name) { out.skipped.append(name) }
                    continue
                }
                var made: [Layer] = []
                if kind == .solid && sl.regions.count > 1 {
                    made = [paint(sl.regions, targets, mentioned)]
                } else {
                    // A region whose devices aren't in the file lights nothing here.
                    for r in sl.regions where r.spots.contains(where: { !$0.cells.isEmpty }) { if let l = layer(kind, r, targets, mentioned) { made.append(l) } }
                }
                for var l in made { l.enabled = sl.enabled; l.opacity = sl.opacity; layers.append(l) }
            }
            if !layers.isEmpty { out.effects.append(Effect(name: src.name, layers: layers)) }
        }
        if out.effects.isEmpty { throw Failure.nothingToShow }
        return out
    }

    // MARK: - Source model

    /// The keys of one source device that a region lights.
    private struct Spot {
        enum Kind { case keys, mouse, other }
        var kind: Kind
        /// A full keyboard rather than a keypad, so keypad keys never land on a keyboard.
        var wide: Bool
        /// Row and column on the device's LED matrix.
        var cells: [(Int, Int)]
        /// The source device's own Prism layout, when Prism knows the device.
        var layout: Layout?
        /// The region covers every LED of the source device, so it covers every key of yours too.
        var whole = false
    }

    private struct Region {
        /// nil = transparent.
        var colors: [RGB?] = []
        var rainbow = false
        var speed: Double?
        var width: Double?
        var angle: Double?
        var spots: [Spot] = []
        /// Product id of each spot (Synapse 3).
        var pids: [Int] = []
    }

    private struct SourceLayer {
        var type: String
        var enabled = true
        var opacity = 1.0
        var regions: [Region] = []
    }

    /// Whether Prism has an equivalent for a Synapse effect type (as the gallery tags them, e.g. "colorwheel").
    static func supports(_ type: String) -> Bool { kind(type) != nil }

    private static func kind(_ t: String) -> LayerKind? {
        let t = t.lowercased()
        if t == "static" { return .solid }
        if t.contains("breath") { return .breathing }
        if t.contains("spectrum") { return .spectrum }
        if t.contains("wave") { return .wave }
        if t.contains("wheel") { return .wheel }
        if t.contains("fire") { return .fire }
        if t.contains("reactive") { return .reactive }
        if t.contains("ripple") { return .ripple }
        if t.contains("starlight") { return .starlight }
        if t.contains("gradient") { return .gradient }
        return nil
    }

    private static func spot(pid: Int, keyboardHint: Bool, cols: Int, cells: [(Int, Int)]) -> Spot {
        if let spec = DeviceCatalog.all[UInt16(truncatingIfNeeded: pid)] {
            let lay = Layout.for(spec, pid: UInt16(truncatingIfNeeded: pid))
            switch spec.kind {
            case .keyboard where lay.isMatrix: return Spot(kind: .keys, wide: lay.cols >= 15, cells: cells, layout: lay)
            case .mouse: return Spot(kind: .mouse, wide: false, cells: cells, layout: lay)
            default: return Spot(kind: .other, wide: false, cells: cells, layout: lay)
            }
        }
        return keyboardHint ? Spot(kind: .keys, wide: cols >= 15, cells: cells, layout: nil)
                            : Spot(kind: .other, wide: false, cells: cells, layout: nil)
    }

    // MARK: - Synapse 3 (XML)

    private static func synapse3(_ data: Data) -> (name: String, layers: [SourceLayer])? {
        guard let doc = try? XMLDocument(data: data), let root = doc.rootElement(), root.name == "LightingEffects" else { return nil }
        func child(_ e: XMLElement, _ n: String) -> XMLElement? { e.elements(forName: n).first }
        func text(_ e: XMLElement, _ n: String) -> String? { child(e, n)?.stringValue }
        func num(_ e: XMLElement, _ n: String) -> Double? { text(e, n).flatMap(Double.init) }
        func byte(_ e: XMLElement, _ n: String) -> UInt8 { UInt8(max(0, min(255, Int(text(e, n) ?? "") ?? 0))) }

        var layers: [SourceLayer] = []
        for le in child(root, "EffectLayers")?.elements(forName: "EffectLayer") ?? [] {
            var sl = SourceLayer(type: text(le, "Effect") ?? "")
            sl.enabled = text(le, "Visible") != "false"
            sl.opacity = max(0, min(1, (num(le, "Alpha") ?? 100) / 100))
            for re in child(le, "Regions")?.elements(forName: "EffectRegion") ?? [] {
                var r = Region()
                r.colors = (child(re, "Colors")?.elements(forName: "RzColor") ?? []).map { c in
                    if text(c, "IsBlank") == "true" || text(c, "Alpha") == "0" { return nil }
                    return RGB(byte(c, "Red"), byte(c, "Green"), byte(c, "Blue"))
                }
                r.rainbow = r.colors.compactMap { $0 }.isEmpty
                // Synapse 3 speeds run 1–10 with 5 as normal; Prism's normal is 1.
                if let s = num(re, "Speed") { r.speed = s / 5 }
                if let w = num(re, "Width") { r.width = w / 100 }
                if let a = num(re, "Angle") { r.angle = a }
                switch text(re, "Duration")?.lowercased() {
                case "short": r.speed = 2
                case "medium": r.speed = 1.2
                case "long": r.speed = 0.6
                default: break
                }
                for item in child(re, "Cells")?.elements(forName: "Item") ?? [] {
                    guard let dev = child(item, "Key").flatMap({ child($0, "Device") }),
                          let pid = Int(text(dev, "Product_ID") ?? "") else { continue }
                    let cells: [(Int, Int)] = (child(item, "Value").flatMap { child($0, "ArrayOfDeviceCell") }?
                        .elements(forName: "DeviceCell") ?? []).compactMap { c in
                            guard let row = Int(text(c, "Row") ?? ""), let col = Int(text(c, "Col") ?? "") else { return nil }
                            return (row, col)
                        }
                    let maxCol = cells.map(\.1).max() ?? 0, maxRow = cells.map(\.0).max() ?? 0
                    r.spots.append(spot(pid: pid, keyboardHint: maxRow >= 3 && maxCol >= 10, cols: maxCol + 1, cells: cells))
                    r.pids.append(pid)
                }
                sl.regions.append(r)
            }
            layers.append(sl)
        }
        // Synapse 3 doesn't list a device's LEDs, so a region is whole when it covers every LED the file uses on it.
        var used: [Int: Set<Int>] = [:]
        for l in layers { for r in l.regions { for (i, s) in r.spots.enumerated() { used[r.pids[i], default: []].formUnion(s.cells.map { $0.0 << 16 | $0.1 }) } } }
        for li in layers.indices { for ri in layers[li].regions.indices { for si in layers[li].regions[ri].spots.indices {
            let s = layers[li].regions[ri].spots[si], all = used[layers[li].regions[ri].pids[si]] ?? []
            layers[li].regions[ri].spots[si].whole = !all.isEmpty && Set(s.cells.map { $0.0 << 16 | $0.1 }).isSuperset(of: all)
        } } }
        return (text(root, "Name") ?? "Synapse", layers)
    }

    // MARK: - Synapse 4 (JSON)

    private static func synapse4(_ data: Data) -> [(name: String, layers: [SourceLayer])]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profiles = root["profiles"] as? [[String: Any]] else { return nil }
        func int(_ v: Any?) -> Int? { (v as? NSNumber)?.intValue }
        func dbl(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        func rgb(_ v: Any?) -> RGB? {
            guard let c = int(v) else { return nil }
            return RGB(UInt8((c >> 16) & 0xFF), UInt8((c >> 8) & 0xFF), UInt8(c & 0xFF))
        }
        /// LEDs as row << 16 | col on Synapse 4's drawing grid.
        func ledKeys(_ v: Any?) -> [Int] {
            (v as? [[String: Any]] ?? []).compactMap { led in
                guard let row = int(led["row"]), let col = int(led["col"]) else { return nil }
                return row << 16 | col
            }
        }

        var out: [(name: String, layers: [SourceLayer])] = []
        for p in profiles {
            // Synapse 4 lists keys on its drawing grid; each device's LedMatrix maps them back to the LED matrix.
            struct Dev { var kind: String; var pid: Int; var cols: Int; var toDevice: [Int: (Int, Int)]; var leds: Set<Int> }
            var devs: [String: Dev] = [:]
            for d in p["devices"] as? [[String: Any]] ?? [] {
                guard let id = d["id"] as? String, let pid = int(d["productId"]) else { continue }
                let cfg = d["config"] as? [String: Any] ?? [:]
                var map: [Int: (Int, Int)] = [:]
                for m in cfg["LedMatrix"] as? [[String: Any]] ?? [] {
                    guard let mp = m["MatrixPos"] as? [NSNumber], let dp = m["DevicePos"] as? [NSNumber], mp.count == 2, dp.count == 2 else { continue }
                    map[mp[0].intValue << 16 | mp[1].intValue] = (dp[0].intValue, dp[1].intValue)
                }
                devs[id] = Dev(kind: (d["category"] as? String ?? "").lowercased(), pid: pid,
                               cols: int(cfg["DeviceMaxCol"]) ?? 0, toDevice: map,
                               leds: Set(ledKeys(d["leds"])))
            }
            var layers: [SourceLayer] = []
            for l in p["layers"] as? [[String: Any]] ?? [] {
                var sl = SourceLayer(type: l["name"] as? String ?? "")
                sl.enabled = l["visible"] as? Bool ?? true
                for reg in l["regions"] as? [[String: Any]] ?? [] {
                    let prm = reg["params"] as? [String: Any] ?? [:]
                    var r = Region()
                    if let stops = prm["colorStops"] as? [[String: Any]] {
                        r.colors = stops.map { rgb($0["Color"]) }
                    } else if prm["color"] != nil {
                        r.colors = [rgb(prm["color"])]
                    }
                    r.rainbow = prm["colorStopsCustom"] as? Bool == false || r.colors.compactMap { $0 }.isEmpty
                    // Synapse 4 speeds have 10 as normal; Prism's normal is 1.
                    if let s = dbl(prm["speed"]) { r.speed = s / 10 }
                    if let w = dbl(prm["width"]) { r.width = w / 100 }
                    if let a = dbl(prm["angle"]) { r.angle = a }
                    for d in reg["devices"] as? [[String: Any]] ?? [] {
                        guard let id = d["id"] as? String, let dev = devs[id] else { continue }
                        let leds = ledKeys(d["leds"])
                        let cells = leds.compactMap { dev.toDevice[$0] }
                        let keyboard = dev.kind == "keyboard" || dev.kind == "keypad"
                        var sp = spot(pid: dev.pid, keyboardHint: keyboard, cols: dev.kind == "keypad" ? 0 : dev.cols, cells: cells)
                        sp.whole = !dev.leds.isEmpty && Set(leds).isSuperset(of: dev.leds)
                        r.spots.append(sp)
                    }
                    sl.regions.append(r)
                }
                layers.append(sl)
            }
            // Synapse 4 lists the top layer first; Prism draws the first layer at the bottom.
            out.append((p["title"] as? String ?? "Synapse", layers.reversed()))
        }
        return out
    }

    // MARK: - Building Prism layers

    /// Cells of `lay` that the spots light. Mice and other zoned devices light as a whole.
    private static func cells(_ spots: [Spot], _ lay: Layout) -> Set<Int> {
        var s = Set<Int>()
        for sp in spots where !sp.cells.isEmpty {
            if lay.isMatrix {
                guard sp.kind == .keys, sp.wide == (lay.cols >= 15) else { continue }
                if sp.whole { s.formUnion(real(lay)); continue }
                for (r, c) in sp.cells where r >= 0 && c >= 0 && r < lay.rows && c < lay.cols { s.insert(r * lay.cols + c) }
            } else if (lay.id == "mouse" && sp.kind == .mouse) || (lay.id != "mouse" && sp.kind == .other) {
                s.formUnion(0..<lay.count)
            }
        }
        return s
    }

    /// Cells that have a key (or zone) to light.
    private static func real(_ lay: Layout) -> Set<Int> {
        if let keys = lay.keys { return Set(keys.map { $0.row * lay.cols + $0.col }) }
        return Set(0..<lay.count)
    }

    private static func layer(_ kind: LayerKind, _ r: Region, _ targets: [Layout], _ mentioned: Set<String>) -> Layer? {
        var l = Layer.make(kind)
        var colors = r.colors
        // Key-press and twinkle effects already fade to nothing; a transparent colour there is just the fade.
        if kind.isInput || kind == .starlight { colors = colors.filter { $0 != nil } }
        if kind == .solid {
            guard let c = colors.first ?? nil else { return nil }
            l.colors = [c]
        } else if r.rainbow || colors.isEmpty {
            l.spectrum = .rainbow
        } else {
            l.colors = Array(colors.map { $0 ?? .black }.prefix(8))
            l.spectrum = .custom
            // Transparent parts of a band show the layers below: black under Lighten changes nothing.
            if colors.contains(where: { $0 == nil }) { l.blend = .lighten }
        }
        if kind.usesSpeed, let s = r.speed { l.speed = max(0.1, min(4, s)) }
        if kind == .wave || kind == .ripple, let w = r.width { l.size = max(0.1, min(3, w)) }
        // Synapse measures angles from straight up, clockwise; Prism from the right, clockwise.
        if kind.usesAngle, let a = r.angle { l.angle = ((a - 90).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
        for lay in targets where mentioned.contains(lay.id) {
            let c = cells(r.spots, lay)
            if c.isEmpty { l.masks[lay.id] = Layer.noKeys }
            else if !c.isSuperset(of: real(lay)) { l.masks[lay.id] = c.sorted() }
        }
        return l
    }

    /// A static layer split into coloured regions: one painted layer.
    private static func paint(_ regions: [Region], _ targets: [Layout], _ mentioned: Set<String>) -> Layer {
        var l = Layer.make(.paint)
        for lay in targets where mentioned.contains(lay.id) {
            var map: [Int: RGB] = [:]
            if lay.isMatrix {
                for r in regions { if let c = r.colors.first ?? nil { for i in cells(r.spots, lay) { map[i] = c } } }
            } else {
                // A zoned device takes the colour of the region that covers most of its LEDs.
                var best = 0
                for r in regions {
                    guard let c = r.colors.first ?? nil, !cells(r.spots, lay).isEmpty else { continue }
                    let n = r.spots.filter { (lay.id == "mouse") == ($0.kind == .mouse) && $0.kind != .keys }.reduce(0) { $0 + $1.cells.count }
                    if n > best { best = n; for i in 0..<lay.count { map[i] = c } }
                }
            }
            l.paint[lay.id] = map
        }
        return l
    }

    // MARK: - Zip

    /// The first XML, JSON or .ChromaEffects file in a zip archive (stored or deflated).
    private static func unzip(_ data: Data) -> Data? {
        let b = [UInt8](data)
        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard b.count >= 22 else { return nil }
        var e = b.count - 22
        let floor = max(0, b.count - 22 - 0xFFFF)
        while e > floor && u32(e) != 0x0605_4B50 { e -= 1 }
        guard u32(e) == 0x0605_4B50 else { return nil }
        var o = u32(e + 16)
        for _ in 0..<u16(e + 10) {
            guard o + 46 <= b.count, u32(o) == 0x0201_4B50 else { return nil }
            let method = u16(o + 10), csize = u32(o + 20), usize = u32(o + 24)
            let nameLen = u16(o + 28), extra = u16(o + 30), comment = u16(o + 32), local = u32(o + 42)
            let name = String(decoding: b[(o + 46)..<min(b.count, o + 46 + nameLen)], as: UTF8.self).lowercased()
            o += 46 + nameLen + extra + comment
            guard name.hasSuffix(".xml") || name.hasSuffix(".json") || name.hasSuffix(".chromaeffects") else { continue }
            guard local + 30 <= b.count, u32(local) == 0x0403_4B50 else { return nil }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + csize <= b.count, usize < 64 << 20 else { return nil }
            let body = Data(b[start..<(start + csize)])
            if method == 0 { return body }
            guard method == 8, usize > 0 else { return nil }
            var out = Data(count: usize)
            let n = out.withUnsafeMutableBytes { dst in
                body.withUnsafeBytes { src in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, usize,
                                              src.bindMemory(to: UInt8.self).baseAddress!, csize, nil, COMPRESSION_ZLIB)
                }
            }
            return n == usize ? out : nil
        }
        return nil
    }
}
