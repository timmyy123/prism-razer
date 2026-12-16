import Foundation
import os
import simd

/// Renders the active layered effect for every device in studio mode, and for the editor preview.
///
/// Cost model: one timer on one queue; buffers are allocated once per device and reused.
/// The timer stops entirely when nothing moves (static layers, no recent key presses), so a
/// static effect costs zero CPU after the first frame.
final class Engine: @unchecked Sendable {
    /// x, y: position on a full-size keyboard (0…1). row/col: the matrix cell that was pressed, or -1.
    /// g: where it happened on the Studio canvas (ripples spread from there across devices).
    struct KeyHit { var x: Float; var y: Float; var row: Int; var col: Int; var g: SIMD2<Float>; var t: Double; var seed: UInt32 }

    /// A device tile shown in the Studio canvas.
    struct PreviewItem: Equatable {
        let id: String; let layout: Layout; let place: Placement
        /// False for a device running its on-device effect: rendered once, not animated.
        var live = true
    }

    private final class Target {
        let id: String
        let layout: Layout
        let device: RazerDevice?
        /// Each LED's position on the Studio canvas.
        let gpts: [SIMD2<Float>]
        var layers: [Prepared] = []
        var accum: [SIMD3<Float>]
        var out: [UInt8]
        var last: [UInt8] = []
        var pending = true
        var live = true
        var rendered = false
        init(id: String, layout: Layout, device: RazerDevice?, place: Placement) {
            self.id = id
            self.layout = layout
            self.device = device
            let x = Float(place.x), y = Float(place.y), w = Float(place.w), h = w * layout.aspect
            gpts = layout.points.map { SIMD2(x + $0.x * w, y + $0.y * h) }
            accum = .init(repeating: .zero, count: layout.count)
            out = .init(repeating: 0, count: layout.count * 3)
        }
    }

    private struct Prepared {
        let layer: Layer
        let palette: [SIMD3<Float>]
        let mask: [Bool]?
        let paint: [SIMD4<Float>]?
        let seed: UInt32
        /// Continuous hue sweep instead of palette stops.
        let rainbow: Bool
    }

    private let q = DispatchQueue(label: "prism.render", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private var effect: Effect?
    private var devices: [RazerDevice] = []
    private var targets: [Target] = []
    private var previewItems: [PreviewItem] = []
    private var placements: [UInt32: Placement] = [:]
    /// Canvas bounds over every device, for effects that span the whole canvas (gradient, fire, wheel).
    private var bmin = SIMD2<Float>(0, 0), bspan = SIMD2<Float>(1, 1)
    private var previewOverride: Effect?
    /// The Studio canvas exists but its window can't be seen: don't render it.
    private var previewHidden = false
    /// The editor whose canvas is shown.
    private var previewOwner: UUID?
    private var hits: [KeyHit] = []
    private var brightness: Float = 1
    private var fps = 30
    private let start = DispatchTime.now().uptimeNanoseconds
    private var hitCounter: UInt32 = 0
    private var lastDeviceFrame: Double = 0

    private let previewLock = OSAllocatedUnfairLock(initialState: [String: [UInt8]]())

    // MARK: API (any thread)

    func configure(effect: Effect?, devices: [RazerDevice], placements: [UInt32: Placement], brightness: Double, fps: Int) {
        q.async { [self] in
            let fpsChanged = fps != self.fps
            self.effect = effect
            self.devices = devices
            self.placements = placements
            self.brightness = Float(brightness)
            self.fps = fps
            if fpsChanged { timer?.cancel(); timer = nil }
            rebuild()
            wake()
        }
    }

    /// Re-send every frame (after wake from sleep, or when a device was switched back to studio mode).
    func invalidate() {
        q.async { [self] in
            for t in targets { t.last = []; t.pending = true }
            wake()
        }
    }

    /// Tiles shown in the Studio canvas by the editor `owner`.
    func setPreview(_ items: [PreviewItem], owner: UUID) {
        q.async { [self] in
            previewOwner = owner
            guard items != previewItems else { return }
            previewItems = items
            rebuild()
            // Preview on screen ↔ not: the timer rate changes (60 fps for the canvas, `fps` for devices only).
            timer?.cancel(); timer = nil
            wake()
        }
    }

    /// The editor `owner` closed. Switching effects opens the next editor before the last one closes,
    /// so this does nothing once another editor has taken the canvas.
    func endPreview(owner: UUID) {
        q.async { [self] in
            guard previewOwner == owner else { return }
            previewOwner = nil
            previewOverride = nil
            previewItems = []
            rebuild()
            timer?.cancel(); timer = nil
            wake()
        }
    }

    /// The Studio canvas's window was hidden or shown again.
    func setPreviewHidden(_ hidden: Bool) {
        q.async { [self] in
            guard hidden != previewHidden else { return }
            previewHidden = hidden
            for t in targets where t.device == nil { t.rendered = false }
            timer?.cancel(); timer = nil
            wake()
        }
    }

    /// Canvas tiles are on screen and need frames.
    private var previewShown: Bool { !previewItems.isEmpty && !previewHidden }

    /// x, y normalised on a full-size keyboard (0…1). Use y > 1 or x > 1 for "off keyboard" (mouse).
    func hit(x: Float, y: Float, row: Int = -1, col: Int = -1) {
        q.async { [self] in
            hitCounter &+= 1
            let g = canvasPoint(x: x, y: y, row: row, col: col)
            hits.append(KeyHit(x: x, y: y, row: row, col: col, g: g, t: now(), seed: hitCounter &* 2654435761))
            if hits.count > 48 { hits.removeFirst(hits.count - 48) }
            wake()
        }
    }

    /// A click on a Studio canvas tile.
    func hit(preview id: String, cell: Int) {
        q.async { [self] in
            guard let t = targets.first(where: { $0.id == id }), cell < t.gpts.count else { return }
            hitCounter &+= 1
            let lay = t.layout
            let (row, col) = lay.isMatrix ? (cell / lay.cols, cell % lay.cols) : (-1, -1)
            let p = lay.points[cell]
            hits.append(KeyHit(x: lay.isMatrix ? p.x : 1.1, y: lay.isMatrix ? p.y : 0.75, row: row, col: col,
                               g: t.gpts[cell], t: now(), seed: hitCounter &* 2654435761))
            wake()
        }
    }

    /// Canvas position of a physical key press (on the first keyboard) or mouse click (on the first mouse).
    private func canvasPoint(x: Float, y: Float, row: Int, col: Int) -> SIMD2<Float> {
        if row >= 0, let k = targets.first(where: { $0.layout.isMatrix }) {
            let lay = k.layout
            if row < lay.rows, col >= 0, col < lay.cols { return k.gpts[row * lay.cols + col] }
        }
        if row < 0, let m = targets.first(where: { !$0.layout.isMatrix }) {
            return m.gpts.reduce(.zero, +) / Float(max(1, m.gpts.count))
        }
        return SIMD2(x, y * 0.3)
    }

    /// Effect shown in the editor preview when it differs from the active one (nil = active).
    func previewEffect(_ e: Effect?) {
        q.async { [self] in
            guard e != previewOverride else { return }
            previewOverride = e
            for t in targets where t.device == nil { t.layers = prepare(previewOverride ?? effect, for: t.layout); t.rendered = false }
            wake()
        }
    }

    func preview(_ id: String) -> [UInt8]? { previewLock.withLock { $0[id] } }

    // MARK: Internals (render queue)

    private func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 }

    private func rebuild() {
        let fallback = Placement(x: 0, y: 0, w: 0.66)
        var list = devices.map { Target(id: "\($0.location)", layout: $0.layout, device: $0, place: placements[$0.location] ?? fallback) }
        for t in list { t.layers = prepare(effect, for: t.layout) }
        for p in previewItems {
            let t = Target(id: p.id, layout: p.layout, device: nil, place: p.place)
            t.live = p.live
            t.layers = prepare(previewOverride ?? effect, for: p.layout)
            list.append(t)
        }
        targets = list
        let all = list.flatMap(\.gpts)
        if let first = all.first {
            var lo = first, hi = first
            for g in all { lo = simd_min(lo, g); hi = simd_max(hi, g) }
            bmin = lo
            bspan = simd_max(hi - lo, SIMD2(repeating: 0.05))
        }
        if previewItems.isEmpty { previewLock.withLock { $0.removeAll() } }
    }

    private func prepare(_ effect: Effect?, for layout: Layout) -> [Prepared] {
        guard let effect else { return [] }
        return effect.layers.enumerated().compactMap { i, l in
            guard l.enabled, l.opacity > 0 else { return nil }
            var mask: [Bool]?
            if let m = l.masks[layout.id], !m.isEmpty {
                var b = [Bool](repeating: false, count: layout.count)
                for idx in m where idx >= 0 && idx < b.count { b[idx] = true }
                mask = b
            }
            var paint: [SIMD4<Float>]?
            if l.kind == .paint {
                var p = [SIMD4<Float>](repeating: .zero, count: layout.count)
                for (idx, c) in l.paint[layout.id] ?? [:] where idx >= 0 && idx < p.count {
                    p[idx] = SIMD4(Float(c.r) / 255, Float(c.g) / 255, Float(c.b) / 255, 1)
                }
                paint = p
            }
            let pal = l.effectiveColors.map { SIMD3<Float>(Float($0.r) / 255, Float($0.g) / 255, Float($0.b) / 255) }
            return Prepared(layer: l, palette: pal.isEmpty ? [SIMD3(1, 1, 1)] : pal, mask: mask, paint: paint,
                            seed: UInt32(truncatingIfNeeded: i &* 7919 &+ 17),
                            rainbow: l.kind.usesSpectrum && l.spectrum == .rainbow)
        }
    }

    private func wake() {
        if timer == nil {
            let t = DispatchSource.makeTimerSource(queue: q)
            // The on-screen canvas renders at 60 fps; devices still get frames at `fps` (see tick()).
            let interval = !previewShown ? 1.0 / Double(max(5, min(60, fps))) : 1.0 / 60
            t.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(4))
            t.setEventHandler { [weak self] in self?.tick() }
            timer = t
            t.resume()
        }
    }

    private func sleep() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let t = now()
        let hitLife = 3.0
        hits.removeAll { t - $0.t > hitLife }
        var animated = false
        var input = false
        let shown = previewShown
        for tg in targets where tg.device != nil || shown {
            for p in tg.layers {
                if p.layer.kind.isAnimated { animated = true }
                if p.layer.kind.isInput { input = true }
            }
        }
        var anyPending = false
        let deviceDue = !previewShown || t - lastDeviceFrame >= 1.0 / Double(max(5, min(60, fps))) - 0.002
        if deviceDue { lastDeviceFrame = t }
        for target in targets {
            if target.device != nil && !deviceDue { if target.pending { anyPending = true }; continue }
            if target.device == nil && (!previewShown || (!target.live && target.rendered)) { continue }
            render(target, t: t)
            target.rendered = true
            if let dev = target.device {
                if target.out != target.last || target.pending {
                    if dev.send(frame: target.out, rowMask: changedRows(target)) {
                        target.last = target.out
                        target.pending = false
                    } else {
                        target.pending = true
                    }
                }
                if target.pending { anyPending = true }
            } else {
                let id = target.id, out = target.out
                previewLock.withLock { $0[id] = out }
            }
        }
        let busy = animated || (input && !hits.isEmpty) || anyPending
        // Keep ticking slowly while the editor preview is open so edits show up; otherwise sleep.
        if !busy && !previewShown { sleep() }
    }

    /// Bit per keyboard row whose colours differ from the last frame sent (all rows if unknown).
    private func changedRows(_ t: Target) -> UInt32 {
        let lay = t.layout
        guard lay.isMatrix, t.last.count == t.out.count, lay.rows <= 32 else { return .max }
        var mask: UInt32 = 0
        let rowBytes = lay.cols * 3
        t.out.withUnsafeBufferPointer { o in
            t.last.withUnsafeBufferPointer { l in
                for r in 0..<lay.rows where memcmp(o.baseAddress! + r * rowBytes, l.baseAddress! + r * rowBytes, rowBytes) != 0 {
                    mask |= 1 << r
                }
            }
        }
        // Nothing changed but a resend was requested (pending): send everything.
        return mask == 0 ? .max : mask
    }

    // MARK: Render

    private func render(_ tg: Target, t: Double) {
        let lay = tg.layout
        let n = lay.count
        for i in 0..<n { tg.accum[i] = .zero }
        for p in tg.layers {
            let l = p.layer
            let op = Float(l.opacity)
            for i in 0..<n {
                if let m = p.mask, !m[i] { continue }
                let (c, a) = sample(p, i: i, pt: lay.points[i], g: tg.gpts[i], lay: lay, t: t)
                let alpha = a * op
                if alpha <= 0.001 { continue }
                let base = tg.accum[i]
                let blended: SIMD3<Float>
                switch l.blend {
                case .normal: blended = c
                case .add: blended = simd_min(base + c, SIMD3(repeating: 1))
                case .multiply: blended = base * c
                case .screen: blended = 1 - (1 - base) * (1 - c)
                case .lighten: blended = simd_max(base, c)
                }
                tg.accum[i] = base + (blended - base) * alpha
            }
        }
        let k = brightness * 255
        for i in 0..<n {
            let v = simd_clamp(tg.accum[i] * k, SIMD3(repeating: 0), SIMD3(repeating: 255))
            tg.out[i * 3] = UInt8(v.x); tg.out[i * 3 + 1] = UInt8(v.y); tg.out[i * 3 + 2] = UInt8(v.z)
        }
        if !lay.isMatrix && lay.zones != 0 {
            // Unused mouse zones: keep black so the frame diff stays stable.
            for z in 0..<4 where lay.zones & (1 << z) == 0 { tg.out[z * 3] = 0; tg.out[z * 3 + 1] = 0; tg.out[z * 3 + 2] = 0 }
        }
    }

    /// Where a key press lands on this layout: the pressed key's own LED when the board has it.
    @inline(__always) private func point(of h: KeyHit, in lay: Layout) -> SIMD2<Float> {
        if h.row >= 0, h.row < lay.rows, h.col >= 0, h.col < lay.cols { return lay.points[h.row * lay.cols + h.col] }
        return SIMD2(h.x, h.y)
    }

    /// Colour + alpha of one layer at one LED.
    /// pt: position within the device (0…1). g: position on the Studio canvas, so spatial effects
    /// (wave, gradient, wheel, fire, ripple) flow across devices the way they are arranged.
    private func sample(_ p: Prepared, i: Int, pt: SIMD2<Float>, g: SIMD2<Float>, lay: Layout, t: Double) -> (SIMD3<Float>, Float) {
        let n = (g - bmin) / bspan // 0…1 across the canvas
        let l = p.layer
        let pal = p.palette
        let speed = Float(l.speed)
        let ft = Float(t)
        switch l.kind {
        case .solid:
            return (pal[0], 1)

        case .breathing:
            let period = 4 / max(0.05, speed)
            let ph = ft / period
            let idx = Int(ph) % pal.count
            let s = sinf(.pi * (ph - floorf(ph)))
            let c = p.rainbow ? hue(fract(floorf(ph) * 0.13)) : pal[idx]
            return (c * (s * s), 1)

        case .spectrum:
            let u = fract(ft * speed * 0.08)
            return (p.rainbow ? hue(u) : cyclic(pal, u), 1)

        case .wave:
            let th = Float(l.angle) * .pi / 180
            let proj = g.x * cosf(th) + g.y * sinf(th)
            let u = fract(proj / max(0.1, Float(l.size)) - ft * speed * 0.3)
            return (p.rainbow ? hue(u) : cyclic(pal, u), 1)

        case .gradient:
            let th = Float(l.angle) * .pi / 180
            let u = simd_clamp((n.x - 0.5) * cosf(th) + (n.y - 0.5) * sinf(th) + 0.5, 0, 1)
            return (p.rainbow ? hue(u * 0.85) : linear(pal, u), 1)

        case .wheel:
            let c: SIMD2<Float> = l.center.map { $0.count == 2 ? SIMD2(Float($0[0]), Float($0[1])) : bmin + bspan * 0.5 }
                ?? bmin + bspan * 0.5
            let a = atan2f(g.y - c.y, g.x - c.x) / (2 * .pi)
            let turn = ft * speed * 0.25 * (l.counterClockwise == true ? 1 : -1)
            let u = fract(a + turn)
            return (p.rainbow ? hue(u) : cyclic(pal, u), 1)

        case .starlight:
            let h1 = rnd(UInt32(i), p.seed)
            let period = (1.2 + h1 * 2.0) / max(0.05, speed)
            let phase = ft / period + rnd(UInt32(i), p.seed &+ 1)
            let cycle = UInt32(truncatingIfNeeded: Int(floorf(phase)))
            let local = phase - floorf(phase)
            guard rnd(UInt32(i) &+ cycle &* 977, p.seed &+ 2) < Float(l.size) else { return (.zero, 0) }
            let env = powf(max(0, sinf(local * .pi)), 3)
            let pick = rnd(UInt32(i) &+ cycle &* 131, p.seed &+ 3)
            let c = p.rainbow ? hue(pick) : pal[min(pal.count - 1, Int(pick * Float(pal.count)))]
            return (c, env)

        case .fire:
            let sc = max(0.2, Float(l.size))
            let noise = vnoise(n.x * 5 * sc, n.y * 3 * sc + ft * speed * 1.6, p.seed)
            let noise2 = vnoise(n.x * 11 * sc, n.y * 7 * sc + ft * speed * 2.7, p.seed &+ 9)
            let heat = simd_clamp(n.y * 1.25 - 0.35 + (noise - 0.5) * 0.9 + (noise2 - 0.5) * 0.35, 0, 1)
            return (p.rainbow ? hue(heat * 0.85) : linear(pal, heat), 1)

        case .reactive:
            var best: Float = 0
            var col = pal[0]
            let life = 1.4 / max(0.05, speed)
            for h in hits {
                let age = Float(t - h.t)
                guard age >= 0, age < life else { continue }
                let near: Bool
                if lay.isMatrix {
                    let hp = point(of: h, in: lay)
                    let dx = (pt.x - hp.x) * lay.units.x, dy = (pt.y - hp.y) * lay.units.y
                    let spread = 0.55 + Float(l.size) * 1.5
                    near = dx * dx + dy * dy <= spread * spread
                } else {
                    near = true // whole device flashes on any key
                }
                guard near else { continue }
                let e = 1 - age / life
                if e > best {
                    best = e
                    col = p.rainbow ? hue(rnd(h.seed, 5)) : pal[Int(h.seed % UInt32(pal.count))]
                }
            }
            return (col, best)

        case .ripple:
            var best: Float = 0
            var col = pal[0]
            let life: Float = 2.2 / max(0.05, speed)
            let w = 0.05 + 0.1 * Float(l.size)
            // Rings spread on the Studio canvas from where the key was pressed, across every device.
            for h in hits {
                let age = Float(t - h.t)
                guard age >= 0, age < life else { continue }
                let r = age * speed * 0.55
                let d = simd_length(g - h.g)
                let ring = max(0, 1 - abs(d - r) / w) * (1 - age / life)
                if ring > best {
                    best = ring
                    col = p.rainbow ? hue(fract(rnd(h.seed, 3) + d * 0.8)) : cyclic(pal, fract(d * 1.5))
                }
            }
            return (col, best)

        case .paint:
            guard let pp = p.paint else { return (.zero, 0) }
            let v = pp[i]
            return (SIMD3(v.x, v.y, v.z), v.w)
        }
    }
}

// MARK: - Maths helpers (allocation-free)

@inline(__always) private func fract(_ x: Float) -> Float { x - floorf(x) }

@inline(__always) private func hue(_ h: Float) -> SIMD3<Float> {
    // Branch-free HSV(h, 1, 1) → RGB.
    let k = SIMD3<Float>(1, 2.0 / 3, 1.0 / 3)
    let p = SIMD3<Float>(fract(h + k.x), fract(h + k.y), fract(h + k.z)) * 6 - 3
    return simd_clamp(simd_abs(p) - 1, SIMD3(repeating: 0), SIMD3(repeating: 1))
}

/// Palette sampled cyclically (last colour blends back to the first).
@inline(__always) private func cyclic(_ pal: [SIMD3<Float>], _ u: Float) -> SIMD3<Float> {
    if pal.count == 1 { return pal[0] }
    let x = u * Float(pal.count)
    let i = Int(x) % pal.count
    let f = x - floorf(x)
    return simd_mix(pal[i], pal[(i + 1) % pal.count], SIMD3(repeating: f))
}

/// Palette sampled end to end.
@inline(__always) private func linear(_ pal: [SIMD3<Float>], _ u: Float) -> SIMD3<Float> {
    if pal.count == 1 { return pal[0] }
    let x = simd_clamp(u, 0, 1) * Float(pal.count - 1)
    let i = min(pal.count - 2, Int(x))
    return simd_mix(pal[i], pal[i + 1], SIMD3(repeating: x - Float(i)))
}

@inline(__always) private func rnd(_ a: UInt32, _ b: UInt32) -> Float {
    var h = a &* 0x9E3779B1 ^ (b &* 0x85EBCA77)
    h ^= h >> 15; h = h &* 0x2C1B3C6D; h ^= h >> 12; h = h &* 0x297A2D39; h ^= h >> 15
    return Float(h & 0xFFFFFF) / Float(0x1000000)
}

private func vnoise(_ x: Float, _ y: Float, _ seed: UInt32) -> Float {
    let xi = floorf(x), yi = floorf(y)
    let fx = x - xi, fy = y - yi
    let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
    let ix = UInt32(bitPattern: Int32(truncatingIfNeeded: Int(xi))), iy = UInt32(bitPattern: Int32(truncatingIfNeeded: Int(yi)))
    let a = rnd(ix &+ iy &* 57, seed), b = rnd(ix &+ 1 &+ iy &* 57, seed)
    let c = rnd(ix &+ (iy &+ 1) &* 57, seed), d = rnd(ix &+ 1 &+ (iy &+ 1) &* 57, seed)
    return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy
}
