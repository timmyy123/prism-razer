import Foundation
import SwiftUI
import AppKit

// MARK: - Colour

struct RGB: Codable, Hashable {
    var r: UInt8, g: UInt8, b: UInt8
    init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }

    static let black = RGB(0, 0, 0), white = RGB(255, 255, 255)
    static let green = RGB(0, 255, 60), red = RGB(255, 0, 0), blue = RGB(0, 80, 255)
    static let orange = RGB(255, 110, 0), yellow = RGB(255, 220, 0), purple = RGB(150, 0, 255), cyan = RGB(0, 230, 255)

    var color: Color { Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }
    init(_ c: Color) {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .black
        self.init(UInt8(max(0, min(1, n.redComponent)) * 255), UInt8(max(0, min(1, n.greenComponent)) * 255),
                  UInt8(max(0, min(1, n.blueComponent)) * 255))
    }
    var binding: Color { color }
}

// MARK: - Devices

enum DeviceKind: String, Codable {
    case keyboard, mouse, mousemat, mousedock, headphone, accessory, egpu

    var title: String {
        switch self {
        case .keyboard: String(localized: "Keyboard")
        case .mouse: String(localized: "Mouse")
        case .mousemat: String(localized: "Mouse mat")
        case .mousedock: String(localized: "Mouse dock")
        case .headphone: String(localized: "Headset")
        case .accessory: String(localized: "Accessory")
        case .egpu: String(localized: "eGPU")
        }
    }

}

struct DeviceSpec {
    struct Flags: OptionSet {
        let rawValue: UInt16
        static let noWave = Flags(rawValue: 1 << 0), noReactive = Flags(rawValue: 1 << 1)
        static let noBreath = Flags(rawValue: 1 << 2), noSpectrum = Flags(rawValue: 1 << 3)
        static let noOff = Flags(rawValue: 1 << 4), noMatrix = Flags(rawValue: 1 << 5)
        static let noLogo = Flags(rawValue: 1 << 6), noScroll = Flags(rawValue: 1 << 7)
        static let noLeft = Flags(rawValue: 1 << 8), noRight = Flags(rawValue: 1 << 9)
    }
    let name: String, kind: DeviceKind, rows: Int, cols: Int, dpiMax: Int, flags: Flags
    init(_ name: String, _ kind: DeviceKind, _ rows: Int, _ cols: Int, _ dpiMax: Int, _ flags: Flags) {
        self.name = name; self.kind = kind; self.rows = rows; self.cols = cols; self.dpiMax = dpiMax; self.flags = flags
    }
}

/// Where a device's LEDs sit in normalised space (0…1), so one effect renders on any device.
struct Layout: Hashable, Identifiable {
    let id: String
    let name: String
    let rows: Int, cols: Int
    let points: [SIMD2<Float>]
    /// height / width, used to keep circles round.
    let aspect: Float
    let isMatrix: Bool
    /// Mouse zone mask (logo, scroll, left, right) or 0.
    let zones: Int32
    /// Real keys (keyboards with a known physical layout). Cells without a key are never drawn.
    var keys: [PhysKey]? = nil
    /// Board size in key units (for keyboards), used to measure distances in "keys".
    var units: SIMD2<Float> = [1, 1]
    var count: Int { points.count }

    static func matrix(rows: Int, cols: Int, macro: Bool = false) -> Layout {
        var p: [SIMD2<Float>] = []
        p.reserveCapacity(rows * cols)
        for r in 0..<rows { for c in 0..<cols { p.append([(Float(c) + 0.5) / Float(cols), (Float(r) + 0.5) / Float(rows)]) } }
        guard let keys = PhysicalLayout.keys(rows: rows, cols: cols, macro: macro) else {
            return Layout(id: "kb\(rows)x\(cols)", name: String(format: String(localized: "Keyboard %d×%d"), rows, cols), rows: rows, cols: cols, points: p,
                          aspect: Float(rows) / Float(cols) * 1.1, isMatrix: true, zones: 0,
                          units: [Float(cols), Float(rows)])
        }
        // Effects sample each LED at the centre of its physical key, so waves follow the real board.
        let size = PhysicalLayout.size(of: keys)
        for k in keys {
            p[k.row * cols + k.col] = [Float((k.x + k.w / 2) / size.w), Float((k.y + k.h / 2) / size.h)]
        }
        let name = (cols == 18 ? String(localized: "Keyboard (tenkeyless)") : String(localized: "Keyboard (full size)"))
            + (macro ? String(localized: " + macro keys") : "")
        return Layout(id: "kb\(rows)x\(cols)\(macro ? "m" : "")", name: name, rows: rows, cols: cols, points: p,
                      aspect: Float(size.h / size.w), isMatrix: true, zones: 0, keys: keys,
                      units: [Float(size.w), Float(size.h)])
    }

    static func mouse(zones: Int32) -> Layout {
        Layout(id: "mouse", name: String(localized: "Mouse"), rows: 1, cols: 4,
               points: [[0.5, 0.68], [0.5, 0.2], [0.09, 0.52], [0.91, 0.52]], aspect: 1.65, isMatrix: false, zones: zones)
    }

    static var single: Layout { Layout(id: "single", name: String(localized: "Single zone"), rows: 1, cols: 1, points: [[0.5, 0.5]],
                               aspect: 1, isMatrix: false, zones: 0) }

    static func `for`(_ spec: DeviceSpec, pid: UInt16) -> Layout {
        if spec.kind == .mouse, let kinds = MouseZones.table[pid] {
            // Real zones from OpenRazer: only RGB zones take colour effects.
            var z: Int32 = 0
            for (i, k) in kinds.enumerated() where k == .rgb { z |= 1 << Int32(i) }
            return .mouse(zones: z)
        }
        switch spec.kind {
        case .keyboard where spec.rows > 0 && spec.cols > 0 && !spec.flags.contains(.noMatrix):
            return .matrix(rows: spec.rows, cols: spec.cols, macro: PhysicalLayout.macroNames.contains(spec.name))
        case .mouse:
            var z: Int32 = 0
            if !spec.flags.contains(.noLogo) { z |= 1 }
            if !spec.flags.contains(.noScroll) { z |= 2 }
            if !spec.flags.contains(.noLeft) { z |= 4 }
            if !spec.flags.contains(.noRight) { z |= 8 }
            return .mouse(zones: z)
        default:
            return .single
        }
    }

    static var mouseLabels: [String] { [String(localized: "Logo"), String(localized: "Scroll wheel"), String(localized: "Left"), String(localized: "Right")] }
}

// MARK: - Studio effects (layered, editable)

enum LayerKind: String, Codable, CaseIterable, Identifiable {
    case solid, breathing, spectrum, wave, gradient, wheel, starlight, fire, reactive, ripple, paint
    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: String(localized: "Static")
        case .breathing: String(localized: "Breathing")
        case .spectrum: String(localized: "Spectrum Cycle")
        case .wave: String(localized: "Wave")
        case .gradient: String(localized: "Gradient")
        case .wheel: String(localized: "Wheel")
        case .starlight: String(localized: "Starlight")
        case .fire: String(localized: "Fire")
        case .reactive: String(localized: "Reactive")
        case .ripple: String(localized: "Ripple")
        case .paint: String(localized: "Custom Paint")
        }
    }
    /// Needs the keyboard listener.
    var isInput: Bool { self == .reactive || self == .ripple }
    /// Changes over time without input.
    var isAnimated: Bool { !(self == .solid || self == .gradient || self == .paint || isInput) }
    /// Takes a colour spectrum (preset or custom). Static and paint use plain colours.
    var usesSpectrum: Bool { !(self == .solid || self == .paint) }
    var usesAngle: Bool { self == .wave || self == .gradient }
    var usesSpeed: Bool { !(self == .solid || self == .gradient || self == .paint) }
    var sizeLabel: String? {
        switch self {
        case .wave: String(localized: "Wavelength")
        case .ripple: String(localized: "Ring width")
        case .starlight: String(localized: "Density")
        case .fire: String(localized: "Scale")
        case .reactive: String(localized: "Spread")
        default: nil
        }
    }
}

/// Colour spectrums an effect can use, like Chroma Studio's presets, or your own colours.
enum Spectrum: String, CaseIterable, Identifiable {
    case rainbow, fire, lava, jungle, forest, ocean, ice, sunset, aurora, neon, candy, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rainbow: String(localized: "Rainbow")
        case .fire: String(localized: "Fire")
        case .lava: String(localized: "Lava")
        case .jungle: String(localized: "Jungle")
        case .forest: String(localized: "Forest")
        case .ocean: String(localized: "Ocean")
        case .ice: String(localized: "Ice")
        case .sunset: String(localized: "Sunset")
        case .aurora: String(localized: "Aurora")
        case .neon: String(localized: "Neon")
        case .candy: String(localized: "Candy")
        case .custom: String(localized: "Custom")
        }
    }
    /// Colour stops (rainbow is a continuous hue sweep and has none).
    var colors: [RGB] {
        switch self {
        case .rainbow, .custom: []
        case .fire: [RGB(255, 0, 0), RGB(255, 90, 0), RGB(255, 176, 0), RGB(255, 224, 0)]
        case .lava: [RGB(48, 0, 0), RGB(160, 0, 0), RGB(255, 48, 0), RGB(255, 128, 0)]
        case .jungle: [RGB(0, 77, 0), RGB(31, 160, 0), RGB(126, 217, 87), RGB(184, 240, 0), RGB(0, 168, 107)]
        case .forest: [RGB(11, 61, 11), RGB(46, 125, 50), RGB(139, 195, 74), RGB(197, 225, 165)]
        case .ocean: [RGB(0, 30, 90), RGB(0, 80, 180), RGB(0, 160, 220), RGB(64, 224, 255), RGB(0, 200, 160)]
        case .ice: [RGB(255, 255, 255), RGB(176, 232, 255), RGB(79, 195, 247), RGB(2, 119, 189)]
        case .sunset: [RGB(255, 78, 80), RGB(252, 145, 58), RGB(249, 212, 35), RGB(232, 23, 93)]
        case .aurora: [RGB(0, 255, 156), RGB(0, 200, 255), RGB(123, 47, 247), RGB(255, 60, 172)]
        case .neon: [RGB(255, 0, 224), RGB(112, 0, 255), RGB(0, 240, 255)]
        case .candy: [RGB(255, 110, 199), RGB(255, 179, 222), RGB(181, 234, 255), RGB(125, 226, 209)]
        }
    }
}

enum Blend: String, Codable, CaseIterable, Identifiable {
    case normal, add, multiply, screen, lighten
    var id: String { rawValue }
    var title: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .add: String(localized: "Add")
        case .multiply: String(localized: "Multiply")
        case .screen: String(localized: "Screen")
        case .lighten: String(localized: "Lighten")
        }
    }
}

struct Layer: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: LayerKind
    var enabled = true
    var colors: [RGB]
    var speed = 1.0
    var angle = 0.0
    var size = 1.0
    var opacity = 1.0
    var blend = Blend.normal
    var rainbow = false
    /// Preset spectrum (Spectrum raw value); nil = custom colours or rainbow per `rainbow`.
    var preset: String?
    /// Wheel: point it turns around, in Studio canvas coordinates; nil = middle of the canvas.
    var center: [Double]?
    /// Wheel: what the centre is on, e.g. "G · Razer Huntsman".
    var centerLabel: String?
    /// Wheel: turn counter-clockwise.
    var counterClockwise: Bool?

    /// The spectrum this layer uses. Setting it keeps `rainbow` in step (firmware offload reads it).
    var spectrum: Spectrum {
        get {
            if let p = preset, let s = Spectrum(rawValue: p) { return s }
            // Spectrum-cycle layers saved before palettes existed have no colours: they were rainbow.
            if kind == .spectrum && colors.isEmpty { return .rainbow }
            return rainbow ? .rainbow : .custom
        }
        set {
            preset = newValue == .custom ? nil : newValue.rawValue
            rainbow = newValue == .rainbow
        }
    }

    /// Colours the engine draws from: the preset's stops or your own.
    var effectiveColors: [RGB] { spectrum == .custom || spectrum == .rainbow ? colors : spectrum.colors }
    /// Layout id → cell indices this layer is limited to. Missing / empty = whole device; `noKeys` = none of it.
    var masks: [String: [Int]] = [:]
    /// A mask that lights nothing (no real cell has index -1), for layers that skip a device.
    static let noKeys = [-1]
    /// Layout id → painted cells (paint layer).
    var paint: [String: [Int: RGB]] = [:]

    static func make(_ kind: LayerKind) -> Layer {
        switch kind {
        case .solid: Layer(kind: kind, colors: [.green])
        case .breathing: Layer(kind: kind, colors: [.green, .purple], rainbow: true)
        case .spectrum: Layer(kind: kind, colors: [.red, .blue], speed: 1, rainbow: true)
        case .wave: Layer(kind: kind, colors: [.cyan, .purple, .red], rainbow: true)
        case .gradient: Layer(kind: kind, colors: [.blue, .purple, .red], rainbow: true)
        case .wheel: Layer(kind: kind, colors: [.green, .cyan, .blue], rainbow: true)
        case .starlight: Layer(kind: kind, colors: [.white, .cyan], size: 0.35, rainbow: true)
        case .fire: Layer(kind: kind, colors: [.black, .red, .orange, .yellow], rainbow: true)
        case .reactive: Layer(kind: kind, colors: [.white], speed: 1.2, size: 0.5, rainbow: true)
        case .ripple: Layer(kind: kind, colors: [.cyan], speed: 1, rainbow: true)
        case .paint: Layer(kind: kind, colors: [.red])
        }
    }
}

struct Effect: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var layers: [Layer]

    var needsInput: Bool { layers.contains { $0.enabled && $0.kind.isInput } }

    static let presets: [Effect] = [
        Effect(name: String(localized: "Spectrum Wave"), layers: [.make(.wave)]),
        Effect(name: String(localized: "Ocean Ripple"), layers: [
            { var l = Layer.make(.gradient); l.colors = [RGB(0, 20, 60), RGB(0, 60, 120)]; l.angle = 90; l.spectrum = .custom; return l }(),
            { var l = Layer.make(.ripple); l.rainbow = false; l.colors = [.cyan]; return l }(),
        ]),
        Effect(name: String(localized: "Night Sky"), layers: [
            { var l = Layer.make(.solid); l.colors = [RGB(5, 0, 25)]; return l }(),
            { var l = Layer.make(.starlight); l.spectrum = .custom; return l }(),
            { var l = Layer.make(.reactive); l.colors = [.white]; l.spectrum = .custom; return l }(),
        ]),
        Effect(name: String(localized: "Inferno"), layers: [{ var l = Layer.make(.fire); l.spectrum = .fire; return l }()]),
        Effect(name: String(localized: "Calm Breathing"), layers: [{ var l = Layer.make(.breathing); l.spectrum = .custom; return l }()]),
    ]
}

// MARK: - On-device (hardware) effects: zero CPU, survives app quit

enum HWMode: String, Codable, CaseIterable, Identifiable {
    case off, staticColor, breathing, spectrum, wave, reactive, starlight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .staticColor: String(localized: "Static")
        case .breathing: String(localized: "Breathing")
        case .spectrum: String(localized: "Spectrum")
        case .wave: String(localized: "Wave")
        case .reactive: String(localized: "Reactive")
        case .starlight: String(localized: "Starlight")
        }
    }
}

struct HardwareEffect: Codable, Equatable {
    var mode = HWMode.spectrum
    var color1 = RGB.green
    var color2 = RGB.purple
    /// 0 = random, 1 or 2
    var colorCount = 1
    /// 1 (fast) … 4 (slow) for reactive/starlight; wave uses it as a 1…4 tempo too.
    var speed = 2
    /// 1 left, 2 right
    var direction = 1
}

struct DeviceSettings: Codable, Equatable {
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DeviceSettings()
        useStudio = try c.decodeIfPresent(Bool.self, forKey: .useStudio) ?? d.useStudio
        hardware = try c.decodeIfPresent(HardwareEffect.self, forKey: .hardware) ?? d.hardware
        brightness = try c.decodeIfPresent(Int.self, forKey: .brightness) ?? d.brightness
        dpi = try c.decodeIfPresent(Int.self, forKey: .dpi)
        dpiStages = try c.decodeIfPresent([Int].self, forKey: .dpiStages) ?? d.dpiStages
        wheel = try c.decodeIfPresent(WheelMode.self, forKey: .wheel)
        logoOn = try c.decodeIfPresent(Bool.self, forKey: .logoOn) ?? d.logoOn
    }
    var useStudio = true
    var hardware = HardwareEffect()
    var brightness = 100
    var dpi: Int?
    var dpiStages: [Int] = [800, 1600, 3200]
    /// Old per-device wheel choice; migrated into AppConfig.mouseWheels on load.
    var wheel: WheelMode?
    /// Single-colour logo LED on or off (mice without RGB, e.g. DeathAdder 1800).
    var logoOn = true
}

/// Where a device sits on the Studio canvas. The canvas is 1 unit wide; y grows downward.
/// The device occupies `w` × `w * layout.aspect`.
struct Placement: Codable, Equatable {
    var x: Double
    var y: Double
    var w: Double

    /// Keyboards on the left, everything else stacked to their right.
    static func defaults(for items: [(key: String, layout: Layout)]) -> [String: Placement] {
        var out: [String: Placement] = [:]
        var ky = 0.0, sy = 0.0
        for it in items {
            if it.layout.isMatrix {
                let w = 0.66
                out[it.key] = Placement(x: 0, y: ky, w: w)
                ky += w * Double(it.layout.aspect) + 0.05
            } else {
                let w = it.layout.id == "mouse" ? 0.2 : 0.2
                out[it.key] = Placement(x: 0.72, y: sy, w: w)
                sy += w * Double(it.layout.aspect) + 0.05
            }
        }
        return out
    }
}

/// How a mouse's wheel gets its direction.
enum WheelMode: String, Codable, CaseIterable, Identifiable {
    /// Apple's default mouse direction, which it calls "natural".
    case antiHuman
    /// REAL-NATURAL, reversed by Prism per scroll event. Needs Prism running.
    case software
    /// REAL-NATURAL, reversed inside the mouse's own memory. Works without Prism, on any computer.
    case firmware
    var id: String { rawValue }
}

struct AppConfig: Codable, Equatable {
    init() {}
    /// Every field is optional on disk: settings saved by an older Prism keep loading after new fields are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppConfig()
        effects = try c.decodeIfPresent([Effect].self, forKey: .effects) ?? d.effects
        activeEffect = try c.decodeIfPresent(UUID.self, forKey: .activeEffect)
        devices = try c.decodeIfPresent([String: DeviceSettings].self, forKey: .devices) ?? d.devices
        mouseWheels = try c.decodeIfPresent([String: WheelMode].self, forKey: .mouseWheels) ?? d.mouseWheels
        wheelFirmwareMice = try c.decodeIfPresent(Set<String>.self, forKey: .wheelFirmwareMice) ?? d.wheelFirmwareMice
        wheelLines = try c.decodeIfPresent([String: Int].self, forKey: .wheelLines) ?? d.wheelLines
        canvas = try c.decodeIfPresent([String: Placement].self, forKey: .canvas) ?? d.canvas
        fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? d.fps
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? d.brightness
        lightingOn = try c.decodeIfPresent(Bool.self, forKey: .lightingOn) ?? d.lightingOn
    }
    var effects: [Effect] = Effect.presets
    var activeEffect: UUID?
    var devices: [String: DeviceSettings] = [:]
    /// Studio canvas position per device (keyed like `devices`). Missing = default arrangement.
    var canvas: [String: Placement] = [:]
    /// Wheel direction per mouse, keyed "VVVV:PPPP". Mice without an entry get REAL-NATURAL (software).
    var mouseWheels: [String: WheelMode] = [:]
    /// Mice ("VVVV:PPPP") that have answered the firmware wheel check once. They keep the firmware option
    /// while asleep, when they can't answer.
    var wheelFirmwareMice: Set<String> = []
    /// Lines scrolled per wheel notch, keyed like `mouseWheels`. Missing = macOS scroll acceleration.
    var wheelLines: [String: Int] = [:]
    var fps = 30
    var brightness = 1.0
    var lightingOn = true

    var active: Effect? { effects.first { $0.id == activeEffect } ?? effects.first }
}

// MARK: - Persistence (plain JSON in Application Support, nothing leaves the machine)

enum ConfigStore {
    static let url: URL = {
        // PRISM_CONFIG=/path/to/config.json runs against another settings file (used for benchmarks).
        if let p = ProcessInfo.processInfo.environment["PRISM_CONFIG"] { return URL(fileURLWithPath: p) }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Prism", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }()

    static func load() -> AppConfig {
        guard let data = try? Data(contentsOf: url) else { return AppConfig() }
        guard var cfg = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            // Never overwrite settings we can't read: keep them aside and start fresh.
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent("config.unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            return AppConfig()
        }
        // Migrate wheel choices that used to live on Razer device settings.
        for (pid, var d) in cfg.devices where d.wheel != nil {
            cfg.mouseWheels["1532:\(pid)"] = cfg.mouseWheels["1532:\(pid)"] ?? d.wheel
            d.wheel = nil
            cfg.devices[pid] = d
        }
        return cfg
    }

    static func save(_ cfg: AppConfig) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(cfg) { try? data.write(to: url, options: .atomic) }
    }
}
