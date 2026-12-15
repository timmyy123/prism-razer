import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import RazerC

/// Live info about a connected device, for the UI.
struct DeviceStatus: Equatable {
    var battery: Int = -1
    var charging = false
    var dpi: Int?
    var pollRate: Int?
    /// Wheel mapping stored in the mouse (PRISM_WHEEL_*), nil until read.
    var wheelFW: Int32?
    var wheelBusy = false
    var wheelFailed = false
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var config: AppConfig {
        didSet { if config != oldValue { configChanged(from: oldValue) } }
    }
    private(set) var devices: [RazerDevice] = []
    var status: [UInt32: DeviceStatus] = [:]
    /// Another app (Razer Synapse / Razer macOS) holding devices exclusively; it overwrites our lighting.
    var conflict: (pid: Int32, name: String)?
    var needsInputPermission = false
    var needsScrollPermission = false
    /// Page the Studio should switch to (set by the menu panel).
    var studioRoute: Route?
    /// Every connected mouse, any brand.
    private(set) var mice: [MouseInfo] = []

    @ObservationIgnored let engine = Engine()
    @ObservationIgnored private let manager = DeviceManager()
    @ObservationIgnored private let keys = KeyListener()
    @ObservationIgnored private let scroll = ScrollReverser()
    @ObservationIgnored private let mouseWatcher = MouseWatcher()
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private var permissionTimer: Timer?
    @ObservationIgnored private var batteryTimer: Timer?
    @ObservationIgnored private var wheelRetryTimer: Timer?
    @ObservationIgnored private var wheelRetries = 0
    @ObservationIgnored private var conflictTimer: Timer?
    @ObservationIgnored private var applied: [UInt32: DeviceSettings] = [:]

    private init() {
        config = ConfigStore.load()
        if config.activeEffect == nil { config.activeEffect = config.effects.first?.id }
    }

    func start() {
        keys.onHit = { [engine] x, y, r, c in engine.hit(x: x, y: y, row: r, col: c) }
        manager.onChange = { [weak self] all, added in self?.devicesChanged(all, added: added) }
        manager.start()
        mouseWatcher.onChange = { [weak self] list in
            guard let self else { return }
            // Razer keyboards also expose a HID mouse interface: only real mice count.
            self.mice = list.filter { m in !self.devices.contains { $0.location == m.location && $0.kind != .mouse } }
            self.updateTaps()
        }
        mouseWatcher.start()
        pushEngine()
        updateTaps()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                AppState.shared.resendAll()
            }
        }
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { _ in
            MainActor.assumeIsolated { AppState.shared.refreshBattery() }
        }
    }

    // MARK: Config → hardware

    private func configChanged(from old: AppConfig) {
        scheduleSave()
        // Any device setting change can move a device between "Studio effect" (streamed) and "On-device effect"
        // (firmware). Comparing saved entries alone misses devices that never had one (they default to Studio).
        if config.effects != old.effects || config.activeEffect != old.activeEffect || config.brightness != old.brightness
            || config.fps != old.fps || config.lightingOn != old.lightingOn || config.devices != old.devices
            || config.canvas != old.canvas {
            pushEngine()
            updateTaps()
        }
        if config.devices != old.devices {
            devices.forEach { applyDeviceSettings($0, force: false) }
            updateTaps() // per-mouse wheel choices feed the scroll hook
        }
        if config.mouseWheels != old.mouseWheels || config.wheelLines != old.wheelLines { updateTaps() }
    }

    func settings(for d: RazerDevice) -> DeviceSettings { config.devices[d.key] ?? DeviceSettings() }

    func binding(for d: RazerDevice) -> Binding<DeviceSettings> {
        Binding(get: { self.settings(for: d) }, set: { self.config.devices[d.key] = $0 })
    }

    /// Firmware effect currently running per device because the Studio effect could be offloaded.
    @ObservationIgnored private var offloaded: [UInt32: HardwareEffect] = [:]
    /// Devices Prism is streaming frames to.
    @ObservationIgnored private var streamed: Set<UInt32> = []

    private func pushEngine() {
        let studio = config.lightingOn ? devices.filter { $0.hasColorLighting && settings(for: $0).useStudio } : []
        var stream: [RazerDevice] = []
        var nowOffloaded: [UInt32: HardwareEffect] = [:]
        for d in studio {
            if let hw = Offload.hardware(for: config.active, device: d, brightness: config.brightness) {
                nowOffloaded[d.location] = hw // the device runs it itself: one command, then zero CPU
            } else {
                stream.append(d)
            }
        }
        // Stop frames to every device that isn't streamed before anything else is sent to it.
        for d in devices { d.streaming = stream.contains { $0 === d } }
        for d in studio { if let hw = nowOffloaded[d.location], offloaded[d.location] != hw { d.apply(hardware: hw) } }
        let resumed = stream.contains { offloaded[$0.location] != nil }
        offloaded = nowOffloaded
        streamed = Set(stream.map(\.location))
        let places = canvasPlacements()
        var byLocation: [UInt32: Placement] = [:]
        for d in devices { byLocation[d.location] = places[d.key] }
        engine.configure(effect: config.active, devices: stream, placements: byLocation, brightness: config.brightness, fps: config.fps)
        if resumed { engine.invalidate() }
    }

    /// Forget what was sent so everything is re-sent (wake from sleep, another app let go of the devices).
    private func resendAll() {
        applied.removeAll()
        offloaded.removeAll()
        devices.forEach { applyDeviceSettings($0, force: true) }
        pushEngine()
        engine.invalidate()
    }

    private func devicesChanged(_ all: [RazerDevice], added: [RazerDevice]) {
        let live = Set(all.map(\.location))
        status = status.filter { live.contains($0.key) }
        applied = applied.filter { live.contains($0.key) }
        devices = all
        for d in added {
            applyDeviceSettings(d, force: true)
            readStatus(d)
        }
        pushEngine()
        mice = mice.filter { m in !all.contains { $0.location == m.location && $0.kind != .mouse } }
        updateTaps()   // e.g. stop the key listener when the last studio device is unplugged
        checkConflict()
    }

    // MARK: Other apps fighting over the devices

    private func checkConflict() {
        var found: (Int32, String)?
        for d in devices {
            var buf = [CChar](repeating: 0, count: 128)
            let pid = prism_owner(d.location, &buf, 128)
            if pid > 0 { found = (pid, String(cString: buf)); break }
        }
        let had = conflict != nil
        conflict = found.map { (pid: $0.0, name: $0.1.isEmpty ? "Another app" : $0.1) }
        if conflict != nil {
            if conflictTimer == nil {
                conflictTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                    MainActor.assumeIsolated { AppState.shared.checkConflict() }
                }
            }
        } else {
            conflictTimer?.invalidate(); conflictTimer = nil
            if had {
                // The other app let go: take the lighting back.
                resendAll()
            }
        }
    }

    func quitConflictingApp() {
        guard let c = conflict, let app = NSRunningApplication(processIdentifier: c.pid) else { return }
        app.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { AppState.shared.checkConflict() }
    }

    private func applyDeviceSettings(_ d: RazerDevice, force: Bool) {
        let s = settings(for: d)
        let prev = force ? nil : applied[d.location]
        applied[d.location] = s
        if prev?.brightness != s.brightness { let b = Int32(s.brightness), z = d.layout.zones; d.run { prism_set_brightness($0, $1, b, z) } }
        if d.hasMonoLogo, prev?.logoOn != s.logoOn || force {
            let on = s.logoOn && config.lightingOn
            d.run { h, _ in prism_logo_led(h, on) }
        }
        if d.hasColorLighting && (!s.useStudio || !config.lightingOn) && (prev?.hardware != s.hardware || prev?.useStudio != s.useStudio || force) {
            d.apply(hardware: config.lightingOn ? s.hardware : HardwareEffect(mode: .off))
        }
        if s.useStudio && prev?.useStudio == false { engine.invalidate() }
        if d.hasDPI {
            if let dpi = s.dpi, prev?.dpi != dpi { d.run { h, _ in prism_set_dpi(h, Int32(dpi)) }; status[d.location, default: .init()].dpi = dpi }
            if let p = s.pollRate, prev?.pollRate != p { d.run { h, _ in prism_set_poll(h, Int32(p)) }; status[d.location, default: .init()].pollRate = p }
        }
    }

    func setLighting(_ on: Bool) {
        config.lightingOn = on
        resendAll()
    }

    // MARK: Studio canvas

    /// Where each lit device sits on the Studio canvas: your arrangement, else the default one.
    func canvasPlacements() -> [String: Placement] {
        let lit = devices.filter(\.hasColorLighting)
        var out = Placement.defaults(for: lit.map { (key: $0.key, layout: $0.layout) })
        for (k, p) in config.canvas where out[k] != nil { out[k] = Placement(x: min(max(0, p.x), 1 - p.w), y: max(0, p.y), w: p.w) }
        return out
    }

    func move(_ d: RazerDevice, to p: Placement) {
        config.canvas[d.key] = Placement(x: min(max(0, p.x), 1 - p.w), y: max(0, p.y), w: p.w)
    }

    func resetCanvas() { config.canvas = [:] }

    // MARK: Mouse wheel direction (per mouse, any brand)

    func razer(for m: MouseInfo) -> RazerDevice? { devices.first { $0.location == m.location } }

    private func reversedInMouse(_ location: UInt32) -> Bool {
        status[location]?.wheelFW == Int32(PRISM_WHEEL_REVERSED)
    }

    /// The wheel mode in effect for a mouse. A mouse that reverses itself shows "firmware" whatever was saved.
    func wheelMode(_ m: MouseInfo) -> WheelMode {
        if reversedInMouse(m.location) { return .firmware }
        return config.mouseWheels[m.key] ?? .software
    }

    func wheelFirmwareSupported(_ m: MouseInfo) -> Bool {
        if config.wheelFirmwareMice.contains(m.key) { return true }
        guard let fw = status[m.location]?.wheelFW else { return false }
        return fw >= Int32(PRISM_WHEEL_FACTORY)
    }

    /// Records the firmware wheel state a mouse reported. A mouse that answers once is remembered as
    /// supported; one that doesn't answer (asleep) is asked again later.
    private func noteWheel(_ d: RazerDevice, _ fw: Int32) {
        status[d.location, default: .init()].wheelFW = fw
        let key = String(format: "1532:%04X", d.pid)
        if fw >= Int32(PRISM_WHEEL_FACTORY), !config.wheelFirmwareMice.contains(key) { config.wheelFirmwareMice.insert(key) }
        if fw == Int32(PRISM_WHEEL_NO_ANSWER) { scheduleWheelRetry() }
    }

    private func probeWheel(_ d: RazerDevice) {
        d.read({ h, _ in prism_wheel_fw_state(h) }) { [weak self] fw in
            guard let self else { return }
            self.noteWheel(d, fw)
            // Chosen "firmware" but the mouse was reset (e.g. on another computer): write it again.
            if self.config.mouseWheels[String(format: "1532:%04X", d.pid)] == .firmware, fw == Int32(PRISM_WHEEL_FACTORY) {
                self.writeWheel(d, reversed: true)
            }
            self.updateTaps()
        }
    }

    /// Asks mice that didn't answer again: every 10 s for two minutes, then every minute, until they do.
    private func scheduleWheelRetry() {
        guard wheelRetryTimer == nil else { return }
        let interval: TimeInterval = wheelRetries < 12 ? 10 : 60
        wheelRetryTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { _ in
            MainActor.assumeIsolated {
                let s = AppState.shared
                s.wheelRetryTimer = nil
                let waiting = s.devices.filter { s.status[$0.location]?.wheelFW == Int32(PRISM_WHEEL_NO_ANSWER) }
                if waiting.isEmpty { s.wheelRetries = 0; return }
                s.wheelRetries += 1
                waiting.forEach(s.probeWheel)
            }
        }
    }

    /// Mouse location → correct in software. Never for a mouse that reverses itself; a mouse set to firmware
    /// that isn't reversed yet is corrected in software until it is.
    private func scrollRules() -> [UInt32: ScrollReverser.Rule] {
        var rules: [UInt32: ScrollReverser.Rule] = [:]
        for m in mice {
            let reverse = !reversedInMouse(m.location) && (config.mouseWheels[m.key] ?? .software) != .antiHuman
            rules[m.location] = .init(reverse: reverse, lines: config.wheelLines[m.key] ?? 0)
        }
        return rules
    }

    /// Lines per wheel notch for a mouse; 0 = macOS scroll acceleration.
    func wheelLines(_ m: MouseInfo) -> Int { config.wheelLines[m.key] ?? 0 }
    func setWheelLines(_ m: MouseInfo, _ lines: Int) {
        config.wheelLines[m.key] = lines > 0 ? min(lines, 10) : nil
    }

    func setWheel(_ m: MouseInfo, _ mode: WheelMode) {
        config.mouseWheels[m.key] = mode
        if let d = razer(for: m) {
            let fw = status[d.location]?.wheelFW
            if mode == .firmware, fw != Int32(PRISM_WHEEL_REVERSED) { writeWheel(d, reversed: true) }
            if mode != .firmware, fw == Int32(PRISM_WHEEL_REVERSED) { writeWheel(d, reversed: false) } // restore factory
        }
        updateTaps()
    }

    private func writeWheel(_ d: RazerDevice, reversed: Bool) {
        status[d.location, default: .init()].wheelBusy = true
        status[d.location, default: .init()].wheelFailed = false
        d.read({ h, _ in (prism_wheel_fw_set(h, reversed), prism_wheel_fw_state(h)) }) { [weak self] r in
            guard let self else { return }
            self.status[d.location, default: .init()].wheelBusy = false
            self.status[d.location, default: .init()].wheelFailed = r.0 != 0
            self.noteWheel(d, r.1)
            self.updateTaps()
        }
    }

    private func readStatus(_ d: RazerDevice) {
        if d.hasBattery {
            d.read({ h, k in (prism_battery(h, k), prism_charging(h, k)) }) { [weak self] v in
                self?.status[d.location, default: .init()].battery = Int(v.0)
                self?.status[d.location, default: .init()].charging = v.1 == 1
            }
        }
        if d.kind == .mouse { probeWheel(d) }
        if d.hasDPI {
            d.read({ h, _ in (prism_get_dpi(h), prism_get_poll(h)) }) { [weak self] v in
                guard let self else { return }
                if self.settings(for: d).dpi == nil, v.0 > 0 { self.status[d.location, default: .init()].dpi = Int(v.0) }
                if self.settings(for: d).pollRate == nil, v.1 > 0 { self.status[d.location, default: .init()].pollRate = Int(v.1) }
            }
        }
    }

    private func refreshBattery() {
        for d in devices where d.hasBattery && (status[d.location]?.battery ?? -1) >= 0 { readStatus(d) }
    }

    // MARK: Event taps (only alive while something needs them)

    @ObservationIgnored private var promptedKeys = false
    @ObservationIgnored private var promptedScroll = false

    private func updateTaps() {
        // Only streamed devices need key events; offloaded reactive effects run in the firmware.
        let wantKeys = config.lightingOn && (config.active?.needsInput ?? false) && !streamed.isEmpty
        if wantKeys { keys.start() } else { keys.stop() }
        let rules = scrollRules()
        scroll.update(deviceRules: rules)
        needsInputPermission = wantKeys && !keys.isRunning
        let wantScroll = rules.values.contains(where: \.active)
        needsScrollPermission = wantScroll && !scroll.isRunning
        // Ask once; after that the user can use the button in the menu.
        if needsInputPermission && !promptedKeys { promptedKeys = true; CGRequestListenEventAccess() }
        if needsScrollPermission && !promptedScroll { promptedScroll = true; ScrollReverser.requestPermission() }
        // Poll for a permission grant only while one is missing.
        if needsInputPermission || needsScrollPermission {
            if permissionTimer == nil {
                permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                    MainActor.assumeIsolated { AppState.shared.updateTaps() }
                }
            }
        } else {
            permissionTimer?.invalidate(); permissionTimer = nil
        }
    }

    func requestPermissions() {
        if needsInputPermission { CGRequestListenEventAccess() }
        if needsScrollPermission { ScrollReverser.requestPermission() }
        let url = needsScrollPermission
            ? "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            : "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }

    // MARK: Effects

    func newEffect() -> UUID {
        let e = Effect(name: String(localized: "New Effect"), layers: [.make(.solid)])
        config.effects.append(e)
        return e.id
    }

    func duplicate(_ id: UUID) -> UUID? {
        guard var e = config.effects.first(where: { $0.id == id }) else { return nil }
        e.id = UUID(); e.name = String(format: String(localized: "%@ copy"), e.name)
        config.effects.append(e)
        return e.id
    }

    func delete(_ id: UUID) {
        config.effects.removeAll { $0.id == id }
        if config.effects.isEmpty { config.effects = Effect.presets }
        if config.activeEffect == id { config.activeEffect = config.effects.first?.id }
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { ConfigStore.save(AppState.shared.config) }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }

    func flush() { saveWork?.perform() }

    // MARK: Login item

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        }
    }
}
