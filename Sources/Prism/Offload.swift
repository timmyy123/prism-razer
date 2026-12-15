import Foundation

/// Decides when a Studio effect can run in the device's own firmware instead of being streamed.
///
/// Firmware effects cost nothing after one USB command, so a plain static / spectrum / wave /
/// breathing / reactive / starlight effect uses 0 % CPU. Only effects firmware can't do
/// (layer stacks, key selections, gradients, fire, ripple, painted keys) are rendered by Prism.
enum Offload {
    static func hardware(for effect: Effect?, device d: RazerDevice, brightness: Double) -> HardwareEffect? {
        guard let effect else { return nil }
        let layers = effect.layers.filter { $0.enabled && $0.opacity > 0 }
        guard layers.count == 1, let l = layers.first, l.opacity >= 0.999 else { return nil }
        // A key selection or painted keys need per-key control.
        if let m = l.masks[d.layout.id], !m.isEmpty { return nil }
        let flags = d.spec.flags
        let keyboardOrMouse = d.kind == .keyboard || d.kind == .mouse

        // Global brightness: colour effects can be pre-scaled; spectrum and wave can't, so they stay in software.
        let b = max(0, min(1, brightness))
        func scaled(_ c: RGB) -> RGB { RGB(UInt8(Double(c.r) * b), UInt8(Double(c.g) * b), UInt8(Double(c.b) * b)) }
        let full = b >= 0.999

        var hw = HardwareEffect()
        switch l.kind {
        case .solid:
            hw.mode = .staticColor
            hw.color1 = scaled(l.colors.first ?? .white)
        case .spectrum where full && l.spectrum == .rainbow && !flags.contains(.noSpectrum):
            hw.mode = .spectrum
        case .wave where full && l.rainbow && !flags.contains(.noWave) && d.kind != .mousedock:
            // Firmware only does horizontal rainbow waves.
            let a = (l.angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
            if a < 20 || a > 340 { hw.direction = 2 } else if abs(a - 180) < 20 { hw.direction = 1 } else { return nil }
            hw.mode = .wave
            hw.speed = tempo(l.speed)
        case .breathing where l.spectrum == .custom && (1...2).contains(l.colors.count) && !flags.contains(.noBreath):
            hw.mode = .breathing
            hw.colorCount = l.colors.count
            hw.color1 = scaled(l.colors[0])
            hw.color2 = scaled(l.colors.count > 1 ? l.colors[1] : l.colors[0])
        case .reactive where keyboardOrMouse && l.spectrum == .custom && !flags.contains(.noReactive) && l.colors.count == 1:
            hw.mode = .reactive
            hw.color1 = scaled(l.colors[0])
            hw.speed = tempo(l.speed)
        case .starlight where (d.kind == .keyboard || d.kind == .headphone) && (l.spectrum == .rainbow || l.spectrum == .custom):
            hw.mode = .starlight
            hw.colorCount = l.rainbow ? 0 : min(2, l.colors.count)
            hw.color1 = scaled(l.colors.first ?? .white)
            hw.color2 = scaled(l.colors.count > 1 ? l.colors[1] : l.colors.first ?? .white)
            hw.speed = min(3, tempo(l.speed))
        default:
            return nil
        }
        return hw
    }

    /// Studio speed (0.1…4, higher = faster) → firmware tempo 1 (fast) … 4 (slow).
    private static func tempo(_ s: Double) -> Int {
        s >= 2 ? 1 : s >= 1.2 ? 2 : s >= 0.7 ? 3 : 4
    }
}
