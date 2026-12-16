import SwiftUI
import AppKit
import QuartzCore

enum EditTool: String, CaseIterable, Identifiable {
    case test, select, paint
    var id: String { rawValue }
    var title: String {
        switch self {
        case .test: String(localized: "Test keys")
        case .select: String(localized: "Select keys")
        case .paint: String(localized: "Paint")
        }
    }
}

/// One device on the Studio canvas (or a stand-in when nothing is connected).
struct CanvasItem: Identifiable {
    let id: String
    let name: String
    let layout: Layout
    let device: RazerDevice?
    /// Key its canvas position is saved under.
    var key: String { device?.key ?? id }
}

struct EffectEditor: View {
    let effectID: UUID
    @Environment(AppState.self) private var state
    @State private var selectedLayer: UUID?
    @FocusState private var nameFocused: Bool
    /// Device tile last clicked: key selection and painting in the inspector refer to its layout.
    @State private var focusLayoutID: String?
    @State private var tool = EditTool.test
    /// Next click on a key or zone sets the selected wheel layer's centre.
    @State private var pickingCenter = false
    @State private var brush = Color.red
    @State private var eraser = false

    private var index: Int? { state.config.effects.firstIndex { $0.id == effectID } }

    /// Every connected device; a generic keyboard and mouse when nothing is plugged in.
    private var items: [CanvasItem] {
        if state.devices.isEmpty {
            return [CanvasItem(id: "kb", name: String(localized: "Keyboard (full size)"), layout: .matrix(rows: 6, cols: 22), device: nil),
                    CanvasItem(id: "mouse", name: String(localized: "Mouse"), layout: .mouse(zones: 15), device: nil)]
        }
        return state.devices.filter(\.hasColorLighting)
            .map { CanvasItem(id: "\($0.location)", name: $0.spec.name, layout: $0.layout, device: $0) }
    }

    /// Canvas positions: your arrangement, else the default one.
    private var places: [String: Placement] {
        state.devices.isEmpty ? Placement.defaults(for: items.map { (key: $0.key, layout: $0.layout) }) : state.canvasPlacements()
    }

    private var previewItems: [Engine.PreviewItem] {
        let p = places
        return items.map {
            Engine.PreviewItem(id: $0.id, layout: $0.layout, place: p[$0.key] ?? Placement(x: 0, y: 0, w: 0.66),
                               live: $0.device.map { state.settings(for: $0).useStudio } ?? true)
        }
    }

    /// Canvas view: nil = Arrange (every device), else one device shown big for per-key editing.
    /// This editor, so closing it never clears the canvas of the editor that replaced it.
    @State private var editorID = UUID()
    @State private var focusID: String?
    /// The user picked "Arrange" themselves: don't jump back to the keyboard.
    @State private var arrangePicked = false

    /// Live drag offset (points) of the tile being moved.
    @State private var drag: (id: String, by: CGSize)?

    private var focusLayout: Layout {
        items.first { $0.layout.id == focusLayoutID }?.layout ?? items.first?.layout ?? .matrix(rows: 6, cols: 22)
    }

    var body: some View {
        if let i = index {
            editor(i)
        } else {
            Text("Effect deleted").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func editor(_ i: Int) -> some View {
        @Bindable var state = state
        let effect = $state.config.effects[i]
        let isActive = state.config.active?.id == effectID
        let shownOn = state.devices.filter { $0.hasColorLighting && state.settings(for: $0).useStudio }.map(\.spec.name)
        ScrollView {
        GlassEffectContainer(spacing: 14) {
            VStack(spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        // Looks like an input so it reads as renamable; a new effect opens with it selected.
                        TextField("Name", text: effect.name)
                            .textFieldStyle(.plain).font(.title2.weight(.semibold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.quaternary.opacity(nameFocused ? 1 : 0.5), in: .rect(cornerRadius: 8))
                            .focused($nameFocused)
                            .frame(maxWidth: 360, alignment: .leading)
                            .help("Rename")
                        if isActive {
                            Text(verbatim: shownOn.isEmpty ? String(localized: "No device uses Studio effects. Switch one on below.")
                                                          : String(format: String(localized: "Shown on: %@"), shownOn.joined(separator: ", ")))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if !isActive {
                        Button("Use This Effect") { state.config.activeEffect = effectID }.buttonStyle(.glassProminent)
                    }
                }

                // The canvas: every device at its place, like Chroma Studio. Drag a device by its name to move it.
                VStack(spacing: 10) {
                    Picker("View", selection: Binding(get: { focusID }, set: { focusID = $0; arrangePicked = $0 == nil })) {
                        Text("Arrange").tag(String?.none)
                        ForEach(items) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    if let f = items.first(where: { $0.id == focusID }) {
                        focused(f, effect: effect, i: i)
                    } else {
                        canvas(effect: effect, i: i)
                    }
                    HStack(spacing: 14) {
                        ForEach(items.filter { $0.device != nil }) { it in
                            let d = it.device!
                            Toggle(isOn: Binding(get: { state.settings(for: d).useStudio },
                                                 set: { state.binding(for: d).wrappedValue.useStudio = $0 })) {
                                Text(verbatim: it.name).lineLimit(1)
                            }
                            .toggleStyle(.checkbox)
                            .help("Studio effect")
                        }
                        Spacer()
                        if !state.config.canvas.isEmpty {
                            Button("Reset layout") { state.resetCanvas() }.buttonStyle(.glass)
                        }
                    }
                    .font(.callout)
                    let unlit = state.devices.filter { !$0.hasColorLighting }
                    if !unlit.isEmpty {
                        Text(verbatim: String(format: String(localized: "No colour lighting, not on the canvas: %@"),
                                              unlit.map(\.spec.name).joined(separator: ", ")))
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack {
                        Text("Tool").fixedSize()
                        Picker("Tool", selection: $tool) { ForEach(EditTool.allCases) { Text($0.title).tag($0) } }
                            .labelsHidden()
                            .pickerStyle(.segmented).frame(width: 300)
                        Spacer()
                        Text(hint).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))

                HStack(alignment: .top, spacing: 14) {
                    LayerList(layers: effect.layers, selected: $selectedLayer)
                        .frame(width: 270)
                    if let li = effect.wrappedValue.layers.firstIndex(where: { $0.id == selectedLayer }) {
                        LayerInspector(layer: effect.layers[li], layoutID: focusLayout.id, tool: $tool, brush: $brush, eraser: $eraser,
                                       pickingCenter: $pickingCenter)
                    } else {
                        Card { Text("Select a layer to edit it.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120) }
                    }
                }
            }
            .padding(18)
        }
        }
        .onAppear {
            if selectedLayer == nil { selectedLayer = effect.wrappedValue.layers.last?.id }
            state.engine.setPreview(previewItems, owner: editorID)
            // The canvas shows this effect even when it isn't the active one.
            previewSync()
        }
        .onChange(of: previewItems) { state.engine.setPreview(previewItems, owner: editorID) }
        // Open on the keyboard (once devices are known), ready for per-key work.
        .onChange(of: items.map(\.id), initial: true) { _, ids in
            if let f = focusID, ids.contains(f) { return }
            if !arrangePicked { focusID = (items.first { $0.layout.isMatrix } ?? items.first)?.id }
        }
        .onChange(of: state.config.effects[i]) { previewSync() }
        .onDisappear {
            state.engine.endPreview(owner: editorID)
        }
        // The name field is the title; the toolbar would only repeat it.
        .navigationTitle(effect.wrappedValue.name)
        .toolbar(removing: .title)
        .task(id: effectID) {
            if state.renameEffect == effectID { state.renameEffect = nil; nameFocused = true }
        }
    }

    /// One device, full width: big enough to pick and paint single keys.
    private func focused(_ item: CanvasItem, effect: Binding<Effect>, i: Int) -> some View {
        let uses = item.device.map { state.settings(for: $0).useStudio } ?? true
        return VStack(alignment: .leading, spacing: 6) {
            if !uses { Text("Uses its on-device effect").font(.caption).foregroundStyle(.secondary) }
            LEDPreview(layout: item.layout, previewID: item.id, engine: state.engine,
                       mask: selectedLayerValue(i).flatMap { $0.masks[item.layout.id] }.map(Set.init) ?? [],
                       showMask: tool == .select) { idx, first in
                focusLayoutID = item.layout.id
                handle(idx, first: first, item: item, effect: effect)
            }
            .aspectRatio(item.layout.isMatrix ? 1 / CGFloat(item.layout.aspect) : 1.4, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: item.layout.isMatrix ? .infinity : 320)
            .opacity(uses ? 1 : 0.35)
        }
        .onAppear { focusLayoutID = item.layout.id }
    }

    /// Devices drawn at their canvas positions, scaled to the available width.
    private func canvas(effect: Binding<Effect>, i: Int) -> some View {
        let p = places
        let header: CGFloat = 26
        let spanX = 1.0 // fixed: dragging never rescales the canvas
        let spanY = items.map { (p[$0.key]?.y ?? 0) + (p[$0.key]?.w ?? 0.5) * Double($0.layout.aspect) }.max() ?? 0.4
        return GeometryReader { geo in
            let scale = geo.size.width / spanX
            ZStack(alignment: .topLeading) {
                ForEach(items) { it in
                    let pl = p[it.key] ?? Placement(x: 0, y: 0, w: 0.66)
                    let off = drag?.id == it.id ? drag!.by : .zero
                    tile(it, size: CGSize(width: pl.w * scale, height: pl.w * Double(it.layout.aspect) * scale),
                         header: header, scale: scale, place: pl, effect: effect, i: i)
                        .offset(x: pl.x * scale + off.width, y: pl.y * scale + off.height)
                }
                // Wheel centre, wherever it is on the canvas.
                if let l = selectedLayerValue(i), l.kind == .wheel {
                    let c = l.center.map { CGPoint(x: $0[0], y: $0[1]) } ?? canvasMiddle(p)
                    CenterMark()
                        .position(x: c.x * scale, y: c.y * scale)
                        .allowsHitTesting(false)
                }
                // Picking the centre: a click anywhere on the canvas, devices or the space between them.
                if pickingCenter {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .named("studioCanvas")) { loc in
                            setCenter(CGPoint(x: loc.x / scale, y: loc.y / scale), effect: effect)
                        }
                        .pointerStyle(.default)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: "studioCanvas")
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(spanX / (spanY + 0.06), contentMode: .fit)
        .padding(.top, header)
    }

    /// Middle of everything on the canvas (where a wheel turns when no centre is picked).
    private func canvasMiddle(_ p: [String: Placement]) -> CGPoint {
        let rects = items.compactMap { it in p[it.key].map { CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.w * Double(it.layout.aspect)) } }
        let all = rects.reduce(CGRect.null) { $0.union($1) }
        return all.isNull ? CGPoint(x: 0.5, y: 0.2) : CGPoint(x: all.midX, y: all.midY)
    }

    /// Puts the selected wheel's centre at a canvas point; names the nearest key or zone if it's on one.
    private func setCenter(_ pt: CGPoint, effect: Binding<Effect>) {
        guard let li = effect.wrappedValue.layers.firstIndex(where: { $0.id == selectedLayer }) else { return }
        let p = places
        var best: (d: Double, label: String)?
        for it in items {
            guard let pl = p[it.key] else { continue }
            let lay = it.layout
            for idx in 0..<lay.count where lay.zones == 0 || lay.zones & (1 << Int32(idx)) != 0 {
                let q = lay.points[idx]
                let gx = pl.x + Double(q.x) * pl.w, gy = pl.y + Double(q.y) * pl.w * Double(lay.aspect)
                let d = hypot(gx - pt.x, gy - pt.y)
                guard best == nil || d < best!.d else { continue }
                let key = lay.keys?.first { $0.row * lay.cols + $0.col == idx }?.label ?? (lay.id == "mouse" ? Layout.mouseLabels[idx] : "")
                best = (d, key.isEmpty ? it.name : "\(key) · \(it.name)")
            }
        }
        effect.wrappedValue.layers[li].center = [pt.x, pt.y]
        effect.wrappedValue.layers[li].centerLabel = (best.map { $0.d < 0.02 } ?? false) ? best!.label : String(localized: "point on the canvas")
        pickingCenter = false
    }

    /// One device on the Arrange canvas: grab it anywhere to move it. (Per-key work happens in the device view.)
    private func tile(_ item: CanvasItem, size: CGSize, header: CGFloat, scale: CGFloat, place: Placement,
                      effect: Binding<Effect>, i: Int) -> some View {
        let uses = item.device.map { state.settings(for: $0).useStudio } ?? true
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: item.name)
                .font(.caption.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                .frame(width: size.width, height: header - 4, alignment: .leading)
            LEDPreview(layout: item.layout, previewID: item.id, engine: state.engine, mask: [], showMask: false) { _, _ in }
                .frame(width: size.width, height: size.height)
                .opacity(uses ? 1 : 0.3)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .pointerStyle(.grabIdle)
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("studioCanvas"))
            .onChanged { drag = (item.id, $0.translation) }
            .onEnded { v in
                drag = nil
                guard let d = item.device else { return }
                state.move(d, to: Placement(x: place.x + v.translation.width / scale,
                                            y: place.y + v.translation.height / scale, w: place.w))
            })
        .help(uses ? "" : String(localized: "Uses its on-device effect"))
        .offset(y: -header)
    }

    private var hint: String {
        if pickingCenter { return String(localized: "Click anywhere on the canvas to put the wheel's centre there") }
        return switch tool {
        case .test: String(localized: "Click keys to trigger reactive and ripple layers")
        case .select: String(localized: "Drag to choose which keys the selected layer lights")
        case .paint: String(localized: "Drag to paint the selected Custom Paint layer")
        }
    }

    private func previewSync() {
        guard let i = index else { return }
        state.engine.previewEffect(state.config.active?.id == effectID ? nil : state.config.effects[i])
    }

    private func selectedLayerValue(_ i: Int) -> Layer? {
        state.config.effects[i].layers.first { $0.id == selectedLayer }
    }

    @State private var dragAdds = true

    private func handle(_ idx: Int, first: Bool, item: CanvasItem, effect: Binding<Effect>) {
        let lay = item.layout
        if pickingCenter {
            guard first, let li = effect.wrappedValue.layers.firstIndex(where: { $0.id == selectedLayer }) else { return }
            // Canvas position of that LED: device placement + its spot within the device.
            let pl = places[item.key] ?? Placement(x: 0, y: 0, w: 0.66)
            let p = lay.points[idx]
            let gx = pl.x + Double(p.x) * pl.w, gy = pl.y + Double(p.y) * pl.w * Double(lay.aspect)
            let key: String = lay.keys?.first { $0.row * lay.cols + $0.col == idx }?.label
                ?? (lay.id == "mouse" ? Layout.mouseLabels[idx] : "")
            effect.wrappedValue.layers[li].center = [gx, gy]
            effect.wrappedValue.layers[li].centerLabel = key.isEmpty ? item.name : "\(key) · \(item.name)"
            pickingCenter = false
            return
        }
        switch tool {
        case .test:
            guard first else { return }
            state.engine.hit(preview: item.id, cell: idx)
        case .select:
            guard let li = effect.wrappedValue.layers.firstIndex(where: { $0.id == selectedLayer }) else { return }
            var set = Set(effect.wrappedValue.layers[li].masks[lay.id] ?? [])
            set.remove(Layer.noKeys[0])
            if first { dragAdds = !set.contains(idx) }
            if dragAdds { set.insert(idx) } else { set.remove(idx) }
            effect.wrappedValue.layers[li].masks[lay.id] = set.sorted()
        case .paint:
            guard let li = effect.wrappedValue.layers.firstIndex(where: { $0.id == selectedLayer }),
                  effect.wrappedValue.layers[li].kind == .paint else { return }
            var map = effect.wrappedValue.layers[li].paint[lay.id] ?? [:]
            let new: RGB? = eraser ? nil : RGB(brush)
            guard map[idx] != new else { return }
            map[idx] = new
            effect.wrappedValue.layers[li].paint[lay.id] = map
        }
    }
}

// MARK: - Preview

struct LEDPreview: View {
    let layout: Layout
    let previewID: String
    let engine: Engine
    let mask: Set<Int>
    let showMask: Bool
    let onCell: (Int, Bool) -> Void

    var body: some View {
        LEDLayerView(layout: layout, previewID: previewID, engine: engine, mask: showMask ? mask : [], onCell: onCell)
    }


    /// Geometry for laying out LEDs of each layout kind.
    struct Geo {
        let layout: Layout
        let size: CGSize
        var cell: CGFloat { min(size.width / CGFloat(layout.cols), size.height / CGFloat(layout.rows)) }
        var origin: CGPoint {
            CGPoint(x: (size.width - cell * CGFloat(layout.cols)) / 2, y: (size.height - cell * CGFloat(layout.rows)) / 2)
        }
        var mouseBody: CGRect {
            let h = min(size.height * 0.96, size.width * 0.96 * CGFloat(layout.aspect)), w = h / CGFloat(layout.aspect)
            return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        }

        /// Mouse outline (y down): rounded front, wider palm, and the left/right button split.
        var mousePath: CGPath {
            let b = mouseBody, p = CGMutablePath()
            p.move(to: CGPoint(x: b.midX, y: b.minY))
            p.addCurve(to: CGPoint(x: b.maxX, y: b.minY + b.height * 0.42),
                       control1: CGPoint(x: b.maxX - b.width * 0.04, y: b.minY), control2: CGPoint(x: b.maxX, y: b.minY + b.height * 0.16))
            p.addCurve(to: CGPoint(x: b.midX, y: b.maxY),
                       control1: CGPoint(x: b.maxX, y: b.maxY - b.height * 0.1), control2: CGPoint(x: b.midX + b.width * 0.36, y: b.maxY))
            p.addCurve(to: CGPoint(x: b.minX, y: b.minY + b.height * 0.42),
                       control1: CGPoint(x: b.midX - b.width * 0.36, y: b.maxY), control2: CGPoint(x: b.minX, y: b.maxY - b.height * 0.1))
            p.addCurve(to: CGPoint(x: b.midX, y: b.minY),
                       control1: CGPoint(x: b.minX, y: b.minY + b.height * 0.16), control2: CGPoint(x: b.minX + b.width * 0.04, y: b.minY))
            p.closeSubpath()
            // Button split: down the middle to the wheel, then across the front of the palm.
            p.move(to: CGPoint(x: b.midX, y: b.minY))
            p.addLine(to: CGPoint(x: b.midX, y: b.minY + b.height * 0.11))
            p.move(to: CGPoint(x: b.midX, y: b.minY + b.height * 0.29))
            p.addLine(to: CGPoint(x: b.midX, y: b.minY + b.height * 0.38))
            p.move(to: CGPoint(x: b.minX + b.width * 0.02, y: b.minY + b.height * 0.4))
            p.addQuadCurve(to: CGPoint(x: b.maxX - b.width * 0.02, y: b.minY + b.height * 0.4),
                           control: CGPoint(x: b.midX, y: b.minY + b.height * 0.33))
            return p
        }
        func enabled(_ i: Int) -> Bool { layout.zones == 0 || layout.zones & (1 << Int32(i)) != 0 }

        func rect(_ i: Int) -> CGRect {
            if layout.isMatrix {
                let r = i / layout.cols, c = i % layout.cols
                return CGRect(x: origin.x + CGFloat(c) * cell, y: origin.y + CGFloat(r) * cell, width: cell, height: cell).insetBy(dx: 2, dy: 2)
            }
            if layout.id == "mouse" {
                // Zones where they sit on a real mouse: wheel between the buttons, logo on the palm, side strips.
                let b = mouseBody
                let p = layout.points[i]
                let c = CGPoint(x: b.minX + CGFloat(p.x) * b.width, y: b.minY + CGFloat(p.y) * b.height)
                let s: CGSize = switch i {
                case 0: CGSize(width: b.width * 0.3, height: b.width * 0.3)
                case 1: CGSize(width: b.width * 0.11, height: b.height * 0.15)
                default: CGSize(width: b.width * 0.06, height: b.height * 0.36)
                }
                return CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height)
            }
            let s = min(size.width, size.height) * 0.8
            return CGRect(x: (size.width - s * 1.6) / 2, y: (size.height - s) / 2, width: s * 1.6, height: s)
        }

        func shape(_ i: Int, _ r: CGRect) -> Path {
            Path(roundedRect: r, cornerRadius: layout.isMatrix ? r.width * 0.2 : min(r.width, r.height) / 2)
        }

        func cell(at p: CGPoint) -> Int? {
            if layout.isMatrix {
                let c = Int((p.x - origin.x) / cell), r = Int((p.y - origin.y) / cell)
                guard p.x >= origin.x, p.y >= origin.y, r < layout.rows, c < layout.cols else { return nil }
                return r * layout.cols + c
            }
            return (0..<layout.count).first { enabled($0) && rect($0).insetBy(dx: -6, dy: -6).contains(p) }
        }
    }
}

// MARK: - Layers

struct LayerList: View {
    @Binding var layers: [Layer]
    @Binding var selected: UUID?

    var body: some View {
        Card("Layers") {
            // Top of the list = drawn last (on top), like an image editor.
            VStack(spacing: 4) {
                ForEach(Array(layers.indices.reversed()), id: \.self) { i in
                    row(i)
                }
            }
            HStack {
                Menu {
                    ForEach(LayerKind.allCases) { k in
                        Button(k.title) { add(k) }
                    }
                } label: { Text("Add Layer") }
                .menuStyle(.button).buttonStyle(.glass).fixedSize()
                Spacer()
            }
        }
    }

    private func row(_ i: Int) -> some View {
        let l = layers[i]
        let isSel = selected == l.id
        return HStack(spacing: 8) {
            Toggle("", isOn: $layers[i].enabled).toggleStyle(.checkbox).labelsHidden().help("Show layer")
            Text(l.kind.title).lineLimit(1)
            if !l.masks.values.allSatisfy(\.isEmpty) {
                Text("keys").font(.caption).foregroundStyle(.secondary).help("Limited to selected keys")
            }
            Spacer()
            Button { move(i, by: 1) } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain).disabled(i == layers.count - 1)
            Button { move(i, by: -1) } label: { Image(systemName: "chevron.down") }.buttonStyle(.plain).disabled(i == 0)
            Button { remove(i) } label: { Image(systemName: "trash") }.buttonStyle(.plain)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(isSel ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture { selected = l.id }
        .opacity(l.enabled ? 1 : 0.5)
    }

    private func add(_ k: LayerKind) {
        let l = Layer.make(k)
        layers.append(l)
        selected = l.id
    }

    private func move(_ i: Int, by d: Int) {
        let j = i + d
        guard layers.indices.contains(j) else { return }
        layers.swapAt(i, j)
    }

    private func remove(_ i: Int) {
        let id = layers[i].id
        layers.remove(at: i)
        if selected == id { selected = layers.last?.id }
    }
}

struct LayerInspector: View {
    @Binding var layer: Layer
    let layoutID: String
    @Binding var tool: EditTool
    @Binding var brush: Color
    @Binding var eraser: Bool
    @Binding var pickingCenter: Bool

    var body: some View {
        Card(verbatim: layer.kind.title) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if layer.kind == .paint {
                        HStack {
                            ColorPicker("Brush", selection: $brush)
                            Toggle("Eraser", isOn: $eraser).toggleStyle(.button)
                            Spacer()
                            Button("Clear") { layer.paint[layoutID] = [:] }.buttonStyle(.glass)
                        }
                        if tool != .paint { Button("Start painting") { tool = .paint }.buttonStyle(.glassProminent) }
                    } else {
                        if layer.kind.usesSpectrum {
                            HStack {
                                Text("Colours").frame(width: 90, alignment: .leading)
                                Picker("Colours", selection: $layer.spectrum) {
                                    ForEach(Spectrum.allCases) { Text($0.title).tag($0) }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 200)
                            }
                            SpectrumBar(colors: layer.spectrum == .rainbow ? nil : layer.effectiveColors)
                                .frame(height: 14)
                            if layer.spectrum == .custom { palette }
                        } else {
                            palette
                        }
                    }
                    if layer.kind.usesSpeed { slider("Speed", $layer.speed, 0.1...4) }
                    if layer.kind.usesAngle { slider("Angle", $layer.angle, 0...360, format: "%.0f°") }
                    if layer.kind == .wheel {
                        HStack {
                            Text(verbatim: layer.centerLabel.map { String(format: String(localized: "Centre: %@"), $0) }
                                 ?? String(localized: "Centre: middle of the canvas"))
                                .lineLimit(1)
                            Spacer()
                            Button(pickingCenter ? String(localized: "Cancel") : String(localized: "Pick centre")) {
                                pickingCenter.toggle()
                            }
                            .buttonStyle(.glass)
                            if layer.center != nil {
                                Button("Reset") { layer.center = nil; layer.centerLabel = nil }.buttonStyle(.glass)
                            }
                        }
                        Picker("Direction", selection: Binding(get: { layer.counterClockwise == true },
                                                               set: { layer.counterClockwise = $0 })) {
                            Text("Clockwise").tag(false)
                            Text("Counter-clockwise").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 300)
                    }
                    if let label = layer.kind.sizeLabel {
                        slider(LocalizedStringKey(label), $layer.size, layer.kind == .starlight ? 0.02...1 : 0.1...3)
                    }
                    Divider()
                    slider("Opacity", $layer.opacity, 0...1)
                    Picker("Blend", selection: $layer.blend) {
                        ForEach(Blend.allCases) { Text($0.title).tag($0) }
                    }
                    .frame(maxWidth: 260)
                    Divider()
                    let mask = layer.masks[layoutID] ?? []
                    let count = mask.filter { $0 >= 0 }.count
                    HStack {
                        if mask.isEmpty { Text("Lights: whole device") }
                        else if count == 0 { Text("Lights: none") }
                        else { Text(String(format: String(localized: "Lights: %d selected keys"), count)) }
                        Spacer()
                        Button(tool == .select ? String(localized: "Done") : String(localized: "Choose Keys")) { tool = tool == .select ? .test : .select }.buttonStyle(.glass)
                        if !mask.isEmpty { Button("All") { layer.masks[layoutID] = nil }.buttonStyle(.glass) }
                    }
                }
                .padding(.trailing, 6)
            }
        }
    }

    private var palette: some View {
        HStack(spacing: 6) {
            Text("Colours")
            ForEach(layer.colors.indices, id: \.self) { i in
                ColorPicker("", selection: Binding(get: { layer.colors[i].color }, set: { layer.colors[i] = RGB($0) }))
                    .labelsHidden()
            }
            Button { layer.colors.append(layer.colors.last ?? .white) } label: { Image(systemName: "plus") }
                .buttonStyle(.glass).disabled(layer.colors.count >= 8)
            Button { layer.colors.removeLast() } label: { Image(systemName: "minus") }
                .buttonStyle(.glass).disabled(layer.colors.count <= 1)
        }
    }

    private func slider(_ title: LocalizedStringKey, _ v: Binding<Double>, _ range: ClosedRange<Double>, format: String = "%.2f") -> some View {
        HStack {
            Text(title).lineLimit(1).minimumScaleFactor(0.75).frame(width: 140, alignment: .leading)
            Slider(value: v, in: range)
            Text(String(format: format, v.wrappedValue)).monospacedDigit().frame(width: 48, alignment: .trailing).foregroundStyle(.secondary)
        }
    }
}


// MARK: - Layer-backed LED view
//
// One CALayer per LED; each frame only swaps backgroundColor inside a no-animation transaction.
// No SwiftUI invalidation, no layout pass and no drawing per frame, so the live preview costs ~nothing.

struct LEDLayerView: NSViewRepresentable {
    let layout: Layout
    let previewID: String
    let engine: Engine
    let mask: Set<Int>
    let onCell: (Int, Bool) -> Void

    func makeNSView(context: Context) -> LEDNSView { LEDNSView(engine: engine) }

    func updateNSView(_ v: LEDNSView, context: Context) {
        v.onCell = onCell
        v.previewID = previewID
        if v.ledLayout != layout { v.ledLayout = layout }
        if v.mask != mask { v.mask = mask; v.applyMask() }
    }

    static func dismantleNSView(_ v: LEDNSView, coordinator: ()) { v.stop() }
}

final class LEDNSView: NSView {
    let engine: Engine
    var ledLayout: Layout? { didSet { rebuild() } }
    var previewID = ""
    var mask: Set<Int> = []
    var onCell: ((Int, Bool) -> Void)?
    private var leds: [CALayer] = []
    private var labels: [CATextLayer] = []
    private let body = CAShapeLayer()
    private var link: CADisplayLink?
    private var lastCell = -1
    private var lastFrame: [UInt8] = []

    init(engine: Engine) {
        self.engine = engine
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(body)
        body.fillColor = nil
        body.strokeColor = NSColor.secondaryLabelColor.withAlphaComponent(0.5).cgColor
        body.lineWidth = 1.5
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private var occlusionObserver: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let o = occlusionObserver { NotificationCenter.default.removeObserver(o); occlusionObserver = nil }
        guard let w = window else { stop(); return }
        occlusionObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.visibilityChanged() }
        }
        visibilityChanged()
    }

    /// The preview only runs while its window can be seen: hidden, minimised or in another Space it costs nothing.
    private func visibilityChanged() {
        let visible = window?.occlusionState.contains(.visible) == true
        engine.setPreviewHidden(!visible)
        if visible { start() } else { stop() }
    }

    /// Redraws in step with the display's refresh, so frames are never shown twice or skipped.
    func start() {
        guard link == nil else { return }
        lastFrame = [] // repaint every key when the preview comes back
        let l = displayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ link: CADisplayLink) { tick() }

    /// Matrix cell shown by each drawn LED (one per physical key on keyboards with a known layout).
    private var cells: [Int] = []

    private func rebuild() {
        leds.forEach { $0.removeFromSuperlayer() }
        labels.forEach { $0.removeFromSuperlayer() }
        leds = []; labels = []; cells = []; lastFrame = []
        guard let layout = ledLayout else { return }
        let scale = window?.backingScaleFactor ?? 2
        var items: [(cell: Int, label: String?)] = []
        if let keys = layout.keys {
            items = keys.map { ($0.row * layout.cols + $0.col, $0.label) }
        } else {
            for i in 0..<layout.count where layout.zones == 0 || layout.zones & (1 << Int32(i)) != 0 {
                items.append((i, layout.id == "mouse" ? Layout.mouseLabels[i] : nil))
            }
        }
        for it in items {
            let l = CALayer()
            l.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
            layer?.addSublayer(l)
            leds.append(l)
            let t = CATextLayer()
            t.string = it.label ?? ""
            t.alignmentMode = .center
            t.foregroundColor = NSColor.white.withAlphaComponent(0.9).cgColor
            t.contentsScale = scale
            t.shadowColor = NSColor.black.cgColor
            t.shadowOpacity = 0.85
            t.shadowRadius = 1.2
            t.shadowOffset = .zero
            t.isHidden = (it.label ?? "").isEmpty
            layer?.addSublayer(t)
            labels.append(t)
            cells.append(it.cell)
        }
        needsLayout = true
        applyMask()
    }

    /// Frame of drawn LED j.
    private func rect(_ j: Int, _ layout: Layout) -> CGRect {
        guard let keys = layout.keys else { return LEDPreview.Geo(layout: layout, size: bounds.size).rect(cells[j]) }
        let size = PhysicalLayout.size(of: keys)
        let inner = bounds.insetBy(dx: max(10, bounds.width * 0.03), dy: max(10, bounds.height * 0.06))
        let s = min(inner.width / size.w, inner.height / size.h)
        let ox = inner.minX + (inner.width - size.w * s) / 2, oy = inner.minY + (inner.height - size.h * s) / 2
        let k = keys[j]
        return CGRect(x: ox + k.x * s, y: oy + k.y * s, width: k.w * s, height: k.h * s).insetBy(dx: 2, dy: 2)
    }

    override func layout() {
        super.layout()
        guard let layout = ledLayout else { return }
        let g = LEDPreview.Geo(layout: layout, size: bounds.size)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        body.fillColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        body.strokeColor = NSColor.labelColor.withAlphaComponent(0.28).cgColor
        body.lineWidth = 1.5
        if layout.keys != nil {
            // Keyboard chassis around the keys.
            let all = leds.indices.map { rect($0, layout) }.reduce(CGRect.null) { $0.union($1) }
            let pad = max(6, min(bounds.width, bounds.height) * 0.035)
            body.path = CGPath(roundedRect: all.insetBy(dx: -pad, dy: -pad), cornerWidth: pad * 1.4, cornerHeight: pad * 1.4, transform: nil)
        } else if layout.id == "mouse" {
            body.path = g.mousePath
        } else {
            body.path = nil
        }
        removeAllToolTips()
        for j in leds.indices {
            let r = rect(j, layout)
            leds[j].frame = r
            leds[j].cornerRadius = layout.isMatrix ? min(r.width, r.height) * 0.18 : min(r.width, r.height) / 2
            if layout.id == "mouse" {
                // Zones are too small to hold text: name on hover.
                labels[j].isHidden = true
                if let t = labels[j].string as? String, !t.isEmpty { addToolTip(r, owner: t as NSString, userData: nil) }
                continue
            }
            // Shrink the legend to fit its key; drop it if it would be unreadable.
            let chars = CGFloat(max(1, (labels[j].string as? String)?.count ?? 1))
            let fs = min(11, r.height * 0.34, (r.width - 3) / (chars * 0.6))
            labels[j].isHidden = fs < 5.5 || ((labels[j].string as? String) ?? "").isEmpty
            labels[j].fontSize = fs
            labels[j].font = NSFont.systemFont(ofSize: fs, weight: .medium)
            labels[j].frame = CGRect(x: r.minX, y: r.midY - fs * 0.62, width: r.width, height: fs * 1.3)
        }
        CATransaction.commit()
    }

    func applyMask() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (j, l) in leds.enumerated() {
            let on = mask.contains(cells[j])
            l.borderWidth = on ? 2 : 0
            l.borderColor = on ? NSColor.white.cgColor : nil
        }
        CATransaction.commit()
    }

    private func tick() {
        guard let layout = ledLayout, let f = engine.preview(previewID), f.count >= layout.count * 3, f != lastFrame else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for j in leds.indices {
            let i = cells[j] * 3
            if lastFrame.count == f.count && f[i] == lastFrame[i] && f[i + 1] == lastFrame[i + 1] && f[i + 2] == lastFrame[i + 2] { continue }
            leds[j].backgroundColor = LEDNSView.color(f[i], f[i + 1], f[i + 2])
        }
        CATransaction.commit()
        lastFrame = f
    }

    /// Colours are created (and colour-matched to the display) once, then reused.
    private static var colors: [UInt32: CGColor] = [:]
    private static func color(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> CGColor {
        let k = UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b)
        if let c = colors[k] { return c }
        if colors.count > 8192 { colors.removeAll(keepingCapacity: true) }
        let c = CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        colors[k] = c
        return c
    }

    // Mouse: click / drag across LEDs.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { lastCell = -1; hit(e) }
    override func mouseDragged(with e: NSEvent) { hit(e) }
    override func mouseUp(with e: NSEvent) { lastCell = -1 }

    private func hit(_ e: NSEvent) {
        guard let layout = ledLayout else { return }
        let p = convert(e.locationInWindow, from: nil)
        guard let j = leds.indices.first(where: { rect($0, layout).insetBy(dx: -1, dy: -1).contains(p) }) else { return }
        let i = cells[j]
        guard i != lastCell else { return }
        onCell?(i, lastCell == -1)
        lastCell = i
    }
}

/// The colours a layer will use, as a strip (rainbow when `colors` is nil).
struct SpectrumBar: View {
    let colors: [RGB]?
    var body: some View {
        let stops: [Color] = colors.map { $0.isEmpty ? [.white] : $0.map(\.color) }
            ?? [.red, .yellow, .green, .cyan, .blue, .purple, .red]
        RoundedRectangle(cornerRadius: 5)
            .fill(LinearGradient(colors: stops.count == 1 ? stops + stops : stops, startPoint: .leading, endPoint: .trailing))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.3)))
    }
}

/// Crosshair marking a wheel's centre on the Studio canvas.
struct CenterMark: View {
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.8), lineWidth: 2).frame(width: 18, height: 18)
            Rectangle().fill(.primary.opacity(0.8)).frame(width: 26, height: 1.5)
            Rectangle().fill(.primary.opacity(0.8)).frame(width: 1.5, height: 26)
        }
        .shadow(color: .black.opacity(0.4), radius: 1)
    }
}
