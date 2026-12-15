import Foundation
import CoreGraphics
import IOKit
import ApplicationServices
import RazerC

// MARK: - Key positions (macOS virtual key code → row/col on the standard 6×22 Razer matrix)

enum KeyMap {
    static let rows = 6, cols = 22

    static let position: [UInt16: (UInt8, UInt8)] = {
        var m: [UInt16: (UInt8, UInt8)] = [:]
        func put(_ r: UInt8, _ c: UInt8, _ codes: UInt16...) { for (i, k) in codes.enumerated() { m[k] = (r, c + UInt8(i)) } }
        put(0, 1, 53)                                           // esc
        put(0, 3, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111) // F1-F12
        put(0, 15, 105, 107, 113)                               // F13-F15 (PrtSc / ScrLk / Pause)
        put(1, 1, 50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51) // ` 1-0 - = ⌫
        put(1, 15, 114, 115, 116)                               // ins home pgup
        put(1, 18, 71, 75, 67, 78)                              // num / * -
        put(2, 1, 48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42) // tab q…p [ ] backslash
        put(2, 15, 117, 119, 121)                               // del end pgdn
        put(2, 18, 89, 91, 92, 69)                              // 7 8 9 +
        put(3, 1, 57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39)     // caps a…l ; '
        put(3, 14, 36)                                          // return
        put(3, 18, 86, 87, 88)                                  // 4 5 6
        put(4, 1, 56, 10, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44)   // shift ISO z…/
        put(4, 14, 60); put(4, 16, 126)                         // rshift ↑
        put(4, 18, 83, 84, 85, 76)                              // 1 2 3 enter
        put(5, 1, 59, 58, 55); put(5, 7, 49)                    // ctrl opt cmd space
        put(5, 11, 54, 61, 63, 62)                              // rcmd ropt fn rctrl
        put(5, 15, 123, 125, 124)                               // ← ↓ →
        put(5, 19, 82, 65)                                      // 0 .
        return m
    }()

    /// Centre of a matrix cell's key on a full-size board, normalised 0…1.
    static func center(row: Int, col: Int) -> SIMD2<Float> { centers[row * cols + col] ?? [(Float(col) + 0.5) / Float(cols), (Float(row) + 0.5) / Float(rows)] }
    private static let centers: [Int: SIMD2<Float>] = {
        let keys = PhysicalLayout.fullSize, size = PhysicalLayout.size(of: keys)
        var m: [Int: SIMD2<Float>] = [:]
        for k in keys { m[k.row * cols + k.col] = [Float((k.x + k.w / 2) / size.w), Float((k.y + k.h / 2) / size.h)] }
        return m
    }()

    /// Labels for drawing the 6×22 matrix in the editor.
    static let labels: [String?] = {
        var l = [String?](repeating: nil, count: rows * cols)
        func put(_ r: Int, _ c: Int, _ s: String) { for (i, k) in s.split(separator: " ").enumerated() { l[r * cols + c + i] = String(k) } }
        put(0, 1, "esc"); put(0, 3, "F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12 prt scr pse"); put(0, 20, "◆")
        put(1, 0, "M1 ` 1 2 3 4 5 6 7 8 9 0 - = ⌫ ins hm pg↑ num / * -")
        put(2, 0, "M2 ⇥ Q W E R T Y U I O P [ ] \\ del end pg↓ 7 8 9 +")
        put(3, 0, "M3 ⇪ A S D F G H J K L ; '"); put(3, 14, "⏎"); put(3, 18, "4 5 6")
        put(4, 0, "M4 ⇧ § Z X C V B N M , . /"); put(4, 14, "⇧"); put(4, 16, "↑"); put(4, 18, "1 2 3 ⌅")
        put(5, 0, "M5 ⌃ ⌥ ⌘"); put(5, 7, "space"); put(5, 11, "⌘ ⌥ fn ⌃ ← ↓ →"); put(5, 19, "0 .")
        return l
    }()
}

// MARK: - Event taps

/// Listen-only keyboard / click tap that feeds reactive and ripple layers. Only runs while an effect needs it.
final class KeyListener {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    var onHit: ((Float, Float, Int, Int) -> Void)?

    var isRunning: Bool { port != nil }
    static var hasPermission: Bool { CGPreflightListenEventAccess() }

    func start() {
        guard port == nil, CGPreflightListenEventAccess() else { return }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                 eventsOfInterest: CGEventMask(mask), callback: { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<KeyListener>.fromOpaque(ctx).takeUnretainedValue()
            switch type {
            case .keyDown:
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
                   let (r, c) = KeyMap.position[UInt16(event.getIntegerValueField(.keyboardEventKeycode))] {
                    let p = KeyMap.center(row: Int(r), col: Int(c))
                    me.onHit?(p.x, p.y, Int(r), Int(c))
                }
            case .leftMouseDown, .rightMouseDown:
                me.onHit?(1.1, 0.75, -1, -1) // "mouse" sits to the right of the keyboard
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let p = me.port { CGEvent.tapEnable(tap: p, enable: true) }
            default: break
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        guard let port else { return }
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        source = nil; port = nil
    }
}

/// Reverses scroll direction per source (mouse wheel vs trackpad), like Scroll Reverser.
/// The hook runs on its own thread, so scrolling never waits for Prism's windows or lighting.
final class ScrollReverser: @unchecked Sendable {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var loop: CFRunLoop?
    /// HID sender → where the event came from (looked up once per device).
    private var sources: [UInt64: Source] = [:]
    private struct Source { let trackpad: Bool; let location: UInt32? }
    /// What to do with one mouse's wheel: flip the direction, and/or scroll a fixed number of lines per notch
    /// (0 = leave macOS acceleration on).
    struct Rule: Equatable {
        var reverse: Bool
        var lines = 0
        var active: Bool { reverse || lines > 0 }
    }
    /// Mouse location → rule. Mice not listed (not identified) get their direction corrected.
    /// Written on the main thread, read on the hook thread.
    var deviceRules: [UInt32: Rule] {
        get { lock.withLock { rules } }
        set { lock.withLock { rules = newValue } }
    }
    private var rules: [UInt32: Rule] = [:]
    private let lock = NSLock()
    /// macOS turns one unaccelerated line into 10 points.
    private static let pointsPerLine: Int64 = 10

    static var hasPermission: Bool { AXIsProcessTrusted() }
    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    var isRunning: Bool { port != nil }

    func update(deviceRules rules: [UInt32: Rule]) {
        deviceRules = rules
        if rules.values.contains(where: \.active) { start() } else { stop() }
    }

    func start() {
        guard port == nil, Self.hasPermission else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
                                 eventsOfInterest: CGEventMask(1 << CGEventType.scrollWheel.rawValue),
                                 callback: { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<ScrollReverser>.fromOpaque(ctx).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let p = me.port { CGEvent.tapEnable(tap: p, enable: true) }
            } else if type == .scrollWheel {
                me.handle(event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        guard let port else { return }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        self.source = source
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            Self.makeRealtime()
            self?.loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Prism scroll"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    /// Real-time scheduling (as audio threads use), so a scroll is handled the moment it arrives instead of
    /// waiting for a slow or sleeping core. The callback takes microseconds, far inside the budget; a thread
    /// that overruns it is demoted by the kernel, never the other way round.
    private static func makeRealtime() {
        var tb = mach_timebase_info()
        mach_timebase_info(&tb)
        func ticks(_ us: Double) -> UInt32 { UInt32(us * 1000 * Double(tb.denom) / Double(tb.numer)) }
        var policy = thread_time_constraint_policy_data_t(period: 0, computation: ticks(100), constraint: ticks(500), preemptible: 1)
        let count = mach_msg_type_number_t(MemoryLayout<thread_time_constraint_policy_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &policy) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_policy_set(pthread_mach_thread_np(pthread_self()), thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), $0, count)
            }
        }
    }

    func stop() {
        if let port { CFMachPortInvalidate(port) }
        if let loop { CFRunLoopStop(loop) }
        source = nil; port = nil; loop = nil
    }

    private func handle(_ e: CGEvent) {
        let continuous = e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let src = source(prism_scroll_sender(e), continuous: continuous)
        if src.trackpad { return } // trackpads are never touched
        let rule = src.location.flatMap { deviceRules[$0] } ?? Rule(reverse: true)
        let rv = rule.reverse
        let rh = false
        let vm: Int64 = rv ? -1 : 1, hm: Int64 = rh ? -1 : 1
        // Fixed distance per wheel notch: replace macOS's accelerated deltas with whole lines.
        // Only for notched wheels; a continuous (free-spin or hi-res) wheel is left as macOS sends it.
        if rule.lines > 0 && !continuous {
            let a1 = e.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let f1 = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            let p1 = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let dir: Int64 = a1 != 0 ? a1.signum() : f1 != 0 ? (f1 > 0 ? 1 : -1) : p1.signum()
            if dir != 0 {
                let lines = Int64(rule.lines) * dir * vm
                // DeltaAxis first: writing it makes macOS recompute the others on its own curve.
                e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: lines)
                e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(lines))
                e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: lines * Self.pointsPerLine)
                if rv { prism_scroll_scale_hid(e, -1, 1) }
            }
            return
        }
        guard rv else { return }

        // Order matters: setting DeltaAxis makes macOS recompute the point/fixed deltas,
        // so the point values are written afterwards to keep smooth scrolling.
        let a1 = e.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let a2 = e.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let p1 = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let p2 = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        let f1 = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let f2 = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        if rv { e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: a1 * vm) }
        if rh { e.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: a2 * hm) }
        if rv {
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: f1 * Double(vm))
            e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: p1 * vm)
        }
        if rh {
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: f2 * Double(hm))
            e.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: p2 * hm)
        }
        prism_scroll_scale_hid(e, Double(vm), Double(hm))
    }

    /// Looks the HID sender up in the I/O Registry once: trackpad or not, and which USB device it is.
    private func source(_ sender: UInt64, continuous: Bool) -> Source {
        guard sender != 0 else { return Source(trackpad: continuous, location: nil) }
        if let v = sources[sender] { return v }
        var trackpad = false
        var location: UInt32?
        var svc = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(sender))
        var depth = 0
        while svc != 0 && depth < 6 {
            if IOObjectConformsTo(svc, "AppleMultitouchTrackpadHIDEventDriver") != 0 { trackpad = true }
            if let t = IORegistryEntryCreateCFProperty(svc, "HIDScrollAccelerationType" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String, t == "HIDTrackpadScrollAcceleration" { trackpad = true }
            if location == nil, let l = IORegistryEntryCreateCFProperty(svc, "LocationID" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber { location = l.uint32Value }
            if trackpad || location != nil { break }
            var parent: io_registry_entry_t = 0
            let kr = IORegistryEntryGetParentEntry(svc, kIOServicePlane, &parent)
            IOObjectRelease(svc)
            svc = kr == KERN_SUCCESS ? parent : 0
            depth += 1
        }
        if svc != 0 { IOObjectRelease(svc) }
        if sources.count > 64 { sources.removeAll() }
        let src = Source(trackpad: trackpad, location: location)
        sources[sender] = src
        return src
    }
}
