import Foundation
import IOKit
import IOKit.usb
import RazerC
import os

/// One open Razer USB device. All USB I/O for it runs on its own serial queue.
final class RazerDevice: @unchecked Sendable, Identifiable {
    let location: UInt32
    let pid: UInt16
    let cKind: Int32
    let spec: DeviceSpec
    let layout: Layout
    private let handle: UnsafeMutableRawPointer
    private let queue: DispatchQueue
    private let busy = OSAllocatedUnfairLock(initialState: false)
    private let streamingFlag = OSAllocatedUnfairLock(initialState: false)
    /// Prism is streaming Studio frames to this device. Switched off before an on-device effect is sent,
    /// so a frame still in flight can't overwrite it.
    var streaming: Bool {
        get { streamingFlag.withLock { $0 } }
        set { streamingFlag.withLock { $0 = newValue } }
    }
    private var closed = false

    var id: UInt32 { location }
    /// Settings key: stable across replugging.
    var key: String { String(format: "%04X", pid) }

    init(location: UInt32, pid: UInt16, cKind: Int32, handle: UnsafeMutableRawPointer) {
        self.location = location
        self.pid = pid
        self.cKind = cKind
        self.handle = handle
        let known = DeviceCatalog.all[pid]
        spec = known ?? DeviceSpec(String(format: "Razer device %04X", pid), RazerDevice.kind(cKind), 0, 0, 16000, [])
        layout = Layout.for(spec, pid: pid)
        queue = DispatchQueue(label: "prism.dev.\(location)", qos: .userInitiated)
    }

    static func kind(_ c: Int32) -> DeviceKind {
        switch c {
        case PRISM_KIND_KEYBOARD.rawValue: .keyboard
        case PRISM_KIND_MOUSE.rawValue: .mouse
        case PRISM_KIND_MOUSE_DOCK.rawValue: .mousedock
        case PRISM_KIND_MOUSE_MAT.rawValue: .mousemat
        case PRISM_KIND_EGPU.rawValue: .egpu
        case PRISM_KIND_HEADPHONE.rawValue: .headphone
        default: .accessory
        }
    }

    var kind: DeviceKind { spec.kind }
    /// Has at least one RGB zone: takes colour effects and appears in the Studio.
    var hasColorLighting: Bool { !(kind == .mouse && layout.zones == 0) }
    /// Single-colour logo LED that can only be switched on or off (e.g. DeathAdder 1800).
    var hasMonoLogo: Bool { kind == .mouse && MouseZones.table[pid]?.first == .mono }
    var hasBattery: Bool { kind == .mouse || kind == .keyboard }
    var hasDPI: Bool { kind == .mouse }

    /// Sends a software frame. If the previous frame is still in flight the frame is dropped
    /// (slow wireless receivers simply run at a lower frame rate). Returns false when dropped.
    @discardableResult
    /// rowMask: keyboard rows that changed since the last frame sent (bit per row).
    func send(frame: [UInt8], rowMask: UInt32 = .max) -> Bool {
        guard streaming else { return true }
        let acquired = busy.withLock { b -> Bool in if b { return false }; b = true; return true }
        guard acquired else { return false }
        queue.async { [self] in
            defer { busy.withLock { $0 = false } }
            guard !closed, streaming else { return }
            frame.withUnsafeBufferPointer { p in
                guard let base = p.baseAddress else { return }
                if layout.isMatrix {
                    prism_frame_matrix(handle, Int32(layout.rows), Int32(layout.cols), base, rowMask)
                } else if kind == .mouse {
                    prism_frame_mouse(handle, base, layout.zones)
                } else {
                    prism_frame_single(handle, cKind, base[0], base[1], base[2])
                }
            }
        }
        return true
    }

    /// Runs a command on the device queue.
    func run(_ body: @escaping (UnsafeMutableRawPointer, Int32) -> Void) {
        queue.async { [self] in if !closed { body(handle, cKind) } }
    }

    func read<T>(_ body: @escaping (UnsafeMutableRawPointer, Int32) -> T, done: @escaping @MainActor (T) -> Void) {
        queue.async { [self] in
            guard !closed else { return }
            let v = body(handle, cKind)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(v) } }
        }
    }

    func apply(hardware hw: HardwareEffect) {
        run { h, k in
            let c = [hw.color1.r, hw.color1.g, hw.color1.b, hw.color2.r, hw.color2.g, hw.color2.b]
            switch hw.mode {
            case .off: prism_hw_off(h, k)
            case .staticColor: prism_hw_static(h, k, hw.color1.r, hw.color1.g, hw.color1.b)
            case .breathing: prism_hw_breath(h, k, Int32(hw.colorCount), c)
            case .spectrum: prism_hw_spectrum(h, k)
            case .wave:
                let speeds: [Int32] = [0x25, 0x55, 0x90, 0xD9]
                prism_hw_wave(h, k, Int32(hw.direction), speeds[max(0, min(3, hw.speed - 1))])
            case .reactive: prism_hw_reactive(h, k, Int32(max(1, min(4, hw.speed))), hw.color1.r, hw.color1.g, hw.color1.b)
            case .starlight: prism_hw_starlight(h, k, Int32(max(1, min(3, hw.speed))), Int32(hw.colorCount), c)
            }
        }
    }

    func close() {
        queue.sync { closed = true; prism_close(handle) }
    }
}

/// Finds Razer devices and keeps the list current as they are plugged / unplugged.
@MainActor
final class DeviceManager {
    private(set) var devices: [RazerDevice] = []
    var onChange: (([RazerDevice], [RazerDevice]) -> Void)?   // (all, added)

    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var pending: DispatchWorkItem?
    private let ioQueue = DispatchQueue(label: "prism.scan", qos: .utility)

    func start() {
        port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, .main)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let cb: IOServiceMatchingCallback = { ctx, iter in
            while case let o = IOIteratorNext(iter), o != 0 { IOObjectRelease(o) }
            guard let ctx else { return }
            let me = Unmanaged<DeviceManager>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.scheduleRescan() }
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            let match = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
            match[kIOPropertyMatchKey] = [kUSBVendorID: 0x1532] // USB matching rules ignore vendor-only keys
            var it: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, type, match, cb, ctx, &it) == KERN_SUCCESS {
                while case let o = IOIteratorNext(it), o != 0 { IOObjectRelease(o) }
                iterators.append(it)
            }
        }
        rescan()
    }

    func scheduleRescan() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.rescan() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w) // let the device finish enumerating
    }

    func rescan() {
        let existing = Dictionary(uniqueKeysWithValues: devices.map { ($0.location, $0) })
        ioQueue.async {
            var buf = [PrismScanEntry](repeating: .init(), count: 32)
            let n = Int(prism_scan(&buf, 32))
            let found = buf.prefix(n)
            let foundLocs = Set(found.map(\.location))
            var keep = existing.values.filter { foundLocs.contains($0.location) }
            let gone = existing.values.filter { !foundLocs.contains($0.location) }
            gone.forEach { $0.close() }
            var added: [RazerDevice] = []
            for e in found where existing[e.location] == nil {
                guard let h = prism_open(e.location) else { continue }
                let d = RazerDevice(location: e.location, pid: e.pid, cKind: e.kind, handle: h)
                added.append(d)
                keep.append(d)
            }
            keep.sort { ($0.kind.rawValue, $0.spec.name) < ($1.kind.rawValue, $1.spec.name) }
            let all = keep
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.devices = all
                    if !gone.isEmpty || !added.isEmpty { self.onChange?(all, added) }
                }
            }
        }
    }
}
