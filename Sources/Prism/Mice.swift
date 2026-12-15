import Foundation
import IOKit
import IOKit.hid

/// A connected mouse of any brand. Scroll correction is set per mouse.
struct MouseInfo: Identifiable, Equatable {
    /// "VVVV:PPPP" (vendor:product): the key its wheel setting is saved under.
    let key: String
    let name: String
    /// LocationID: matches the scroll hook's lookup and Razer device locations.
    let location: UInt32
    var id: UInt32 { location }
    var isRazer: Bool { key.hasPrefix("1532:") }
}

/// Watches the I/O Registry for HID mice (usage page 1, usage 2). Trackpads are left out.
/// Reads registry properties only: no Input Monitoring needed.
@MainActor
final class MouseWatcher {
    var onChange: (([MouseInfo]) -> Void)?
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var pending: DispatchWorkItem?

    private static func matching() -> NSMutableDictionary {
        let m = IOServiceMatching("IOHIDDevice") as NSMutableDictionary
        m[kIOPropertyMatchKey] = [kIOHIDPrimaryUsagePageKey: kHIDPage_GenericDesktop, kIOHIDPrimaryUsageKey: kHIDUsage_GD_Mouse]
        return m
    }

    func start() {
        port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, .main)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let cb: IOServiceMatchingCallback = { ctx, iter in
            while case let o = IOIteratorNext(iter), o != 0 { IOObjectRelease(o) }
            guard let ctx else { return }
            let me = Unmanaged<MouseWatcher>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.schedule() }
        }
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, type, Self.matching(), cb, ctx, &it) == KERN_SUCCESS {
                while case let o = IOIteratorNext(it), o != 0 { IOObjectRelease(o) }
                iterators.append(it)
            }
        }
        scan()
    }

    private func schedule() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.scan() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func scan() {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, Self.matching(), &iter) == KERN_SUCCESS else { return }
        var seen = Set<UInt32>()
        var mice: [MouseInfo] = []
        while case let svc = IOIteratorNext(iter), svc != 0 {
            defer { IOObjectRelease(svc) }
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(svc, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            let name = (prop(kIOHIDProductKey) as? String) ?? String(localized: "Mouse")
            if name.localizedCaseInsensitiveContains("trackpad") { continue }
            if IOObjectConformsTo(svc, "AppleMultitouchTrackpadHIDEventDriver") != 0 { continue }
            guard let loc = (prop(kIOHIDLocationIDKey) as? NSNumber)?.uint32Value, seen.insert(loc).inserted else { continue }
            let vid = (prop(kIOHIDVendorIDKey) as? NSNumber)?.intValue ?? 0
            let pid = (prop(kIOHIDProductIDKey) as? NSNumber)?.intValue ?? 0
            mice.append(MouseInfo(key: String(format: "%04X:%04X", vid, pid), name: name, location: loc))
        }
        IOObjectRelease(iter)
        mice.sort { ($0.name, $0.location) < ($1.name, $1.location) }
        onChange?(mice)
    }
}
