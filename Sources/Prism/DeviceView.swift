import SwiftUI
import RazerC

struct DeviceView: View {
    let device: RazerDevice
    @Environment(AppState.self) private var state
    @State private var dpiDraft: Double = 800

    var body: some View {
        let s = state.binding(for: device)
        let st = state.status[device.location]
        ScrollView {
            GlassEffectContainer(spacing: 14) {
                VStack(spacing: 14) {
                    Card {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.spec.name).font(.title2.weight(.semibold))
                                Text(verbatim: "\(device.kind.title) · USB \(String(format: "1532:%04X", device.pid))" + (device.layout.isMatrix ? " · \(device.layout.name)" : ""))
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            BatteryBadge(status: st).font(.title3)
                        }
                    }

                    if device.hasColorLighting {
                        Card("Lighting") {
                            FieldRow("Source") {
                                Picker("Source", selection: s.useStudio) {
                                    Text("Studio effect").tag(true)
                                    Text("On-device effect").tag(false)
                                }
                                .pickerStyle(.segmented)
                                .fixedSize()
                            }
                            if s.wrappedValue.useStudio {
                                Text(verbatim: String(format: String(localized: "Shows the active Studio effect (%@). Rendered by Prism, nothing is written to the device's memory."),
                                                  state.config.active?.name ?? String(localized: "none")))
                                    .font(.callout).foregroundStyle(.secondary)
                            } else {
                                HardwareEditor(hw: s.hardware, flags: device.spec.flags, kind: device.kind)
                                Text("Runs on the device itself: zero CPU, keeps going after Prism quits.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            HStack {
                                Text("Brightness").lineLimit(1).minimumScaleFactor(0.75).frame(width: 140, alignment: .leading)
                                Slider(value: Binding(get: { Double(s.wrappedValue.brightness) }, set: { s.wrappedValue.brightness = Int($0) }),
                                       in: 0...100, step: 5)
                                Text("\(s.wrappedValue.brightness)%").monospacedDigit().frame(width: 44, alignment: .trailing)
                            }
                        }
                    } else {
                        Card("Lighting") {
                            if device.hasMonoLogo {
                                SwitchRow("Logo light", isOn: s.logoOn)
                                Text("Single-colour logo LED: it can only be switched on or off.")
                                    .font(.callout).foregroundStyle(.secondary)
                            } else {
                                Text("This mouse has no lighting.").font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }

                    if let m = state.mice.first(where: { $0.location == device.location }) {
                        WheelCard(mouse: m)
                    }

                    if device.hasDPI {
                        Card("Sensitivity") {
                            HStack {
                                Text("DPI").lineLimit(1).minimumScaleFactor(0.75).frame(width: 140, alignment: .leading)
                                Slider(value: $dpiDraft, in: 100...Double(max(200, device.spec.dpiMax)), step: 50) { editing in
                                    if !editing { s.wrappedValue.dpi = Int(dpiDraft) }
                                }
                                Text("\(Int(dpiDraft))").monospacedDigit().frame(width: 56, alignment: .trailing)
                            }
                            HStack(spacing: 8) {
                                Text("Stages").lineLimit(1).minimumScaleFactor(0.75).frame(width: 140, alignment: .leading)
                                ForEach(s.wrappedValue.dpiStages.indices, id: \.self) { i in
                                    let v = s.wrappedValue.dpiStages[i]
                                    Button("\(v)") { dpiDraft = Double(v); s.wrappedValue.dpi = v }
                                        .buttonStyle(s.wrappedValue.dpi == v ? AnyButtonStyle(.glassProminent) : AnyButtonStyle(.glass))
                                        .contextMenu { Button("Remove") { s.wrappedValue.dpiStages.remove(at: i) } }
                                }
                                Button { s.wrappedValue.dpiStages.append(Int(dpiDraft)); s.wrappedValue.dpiStages.sort() } label: {
                                    Image(systemName: "plus")
                                }
                                .buttonStyle(.glass)
                                .help("Save current DPI as a stage")
                            }
                        }
                    }

                    if device.kind == .mouse || device.kind == .keyboard, let hz = st?.pollRate {
                        Card("Polling rate") {
                            FieldRow("Polling rate") {
                                switch hz {
                                case PollRate.extended: Text("Highest available")
                                case PollRate.fixed: Text("Set by the device")
                                default: Text(verbatim: "\(hz) Hz").monospacedDigit()
                                }
                            }
                            Group {
                                if hz == PollRate.fixed {
                                    Text("Deliberately not a setting. This model doesn't let Prism change its polling rate, so it runs at its own rate.")
                                } else {
                                    Text("Deliberately not a setting: Prism always runs the device at the highest polling rate it supports.")
                                }
                            }
                            .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle(device.spec.name)
        .toolbar(removing: .title)
        .onAppear { dpiDraft = Double(s.wrappedValue.dpi ?? st?.dpi ?? 800) }
        .task(id: device.location) { state.refreshBattery(device.location) }
        .onChange(of: st?.dpi) { _, v in if let v, s.wrappedValue.dpi == nil { dpiDraft = Double(v) } }
    }
}

struct AnyButtonStyle: PrimitiveButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: PrimitiveButtonStyle>(_ s: S) { make = { AnyView(s.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

struct HardwareEditor: View {
    @Binding var hw: HardwareEffect
    let flags: DeviceSpec.Flags
    let kind: DeviceKind

    private var modes: [HWMode] {
        HWMode.allCases.filter { m in
            switch m {
            case .off: !flags.contains(.noOff)
            case .breathing: !flags.contains(.noBreath)
            case .spectrum: !flags.contains(.noSpectrum)
            case .wave: !flags.contains(.noWave) && kind != .mousedock
            case .reactive: !flags.contains(.noReactive) && (kind == .keyboard || kind == .mouse)
            case .starlight: kind == .keyboard || kind == .headphone
            case .staticColor: true
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FieldRow("Effect") {
                Picker("Effect", selection: $hw.mode) { ForEach(modes) { Text($0.title).tag($0) } }
                    .fixedSize()
            }
            switch hw.mode {
            case .staticColor:
                color("Colour", $hw.color1)
            case .breathing, .starlight:
                FieldRow("Colours") {
                    Picker("Colours", selection: $hw.colorCount) { Text("Random").tag(0); Text("One").tag(1); Text("Two").tag(2) }
                        .pickerStyle(.segmented).fixedSize()
                }
                if hw.colorCount >= 1 { color("Colour 1", $hw.color1) }
                if hw.colorCount >= 2 { color("Colour 2", $hw.color2) }
                if hw.mode == .starlight { speed(3) }
            case .reactive:
                color("Colour", $hw.color1); speed(4)
            case .wave:
                FieldRow("Direction") {
                    Picker("Direction", selection: $hw.direction) { Text("Left").tag(1); Text("Right").tag(2) }
                        .pickerStyle(.segmented).fixedSize()
                }
                speed(4)
            case .off, .spectrum:
                EmptyView()
            }
        }
    }

    private func color(_ t: LocalizedStringKey, _ c: Binding<RGB>) -> some View {
        FieldRow(t) {
            ColorPicker(t, selection: Binding(get: { c.wrappedValue.color }, set: { c.wrappedValue = RGB($0) }))
        }
    }

    private func speed(_ max: Int) -> some View {
        FieldRow("Speed") {
            Picker("Speed", selection: $hw.speed) {
                ForEach(1...max, id: \.self) { Text($0 == 1 ? "Fast" : ($0 == max ? "Slow" : "\($0)")).tag($0) }
            }
            .pickerStyle(.segmented).fixedSize()
        }
    }
}

/// Scroll wheel direction for one mouse. The same card appears on the mouse's Studio page and in Settings.
struct WheelCard: View {
    let mouse: MouseInfo
    /// Show the mouse's name as the title (Settings lists several mice).
    var named = false
    @Environment(AppState.self) private var state

    var body: some View {
        let st = state.status[mouse.location]
        Group {
            if named { Card(verbatim: mouse.name) { content(st) } } else { Card("Scroll wheel") { content(st) } }
        }
    }

    private var directionPicker: some View {
        Picker("Direction", selection: Binding(get: { state.wheelMode(mouse) }, set: { state.setWheel(mouse, $0) })) {
            Text("ANTI-HUMAN (macOS)").tag(WheelMode.antiHuman)
            Text("REAL-NATURAL (software)").tag(WheelMode.software)
            if state.wheelFirmwareSupported(mouse) {
                Text("REAL-NATURAL (firmware)").tag(WheelMode.firmware)
            }
        }
    }

    @ViewBuilder private func content(_ st: DeviceStatus?) -> some View {
        ViewThatFits(in: .horizontal) {
            directionPicker.pickerStyle(.segmented).fixedSize()
            directionPicker.pickerStyle(.radioGroup)
        }
        .labelsHidden()
        .disabled(st?.wheelBusy == true)
        Group {
            if st?.wheelBusy == true {
                Text("Writing to the mouse…")
            } else if st?.wheelFailed == true {
                Text("The mouse didn't accept the change. Prism corrects it in software meanwhile.").foregroundStyle(.orange)
            } else {
                switch state.wheelMode(mouse) {
                case .antiHuman:
                    Text("Apple's default: wheel down moves the page up.")
                case .software:
                    Text("Prism corrects this mouse's wheel while it runs. Needs Accessibility access.")
                case .firmware:
                    Text("0 overhead: stored in the mouse's firmware. Works without Prism and on any computer you plug it into. Pick another option to restore the factory setting.")
                }
            }
            if st?.wheelFW == Int32(PRISM_WHEEL_CUSTOM) {
                Text("The mouse has a custom wheel mapping. Choosing \"firmware\" replaces it.")
            } else if mouse.isRazer, st?.wheelFW == Int32(PRISM_WHEEL_NO_ANSWER) {
                Text("The mouse isn't answering. Move it to wake it; Prism checks again shortly.")
            } else if mouse.isRazer, st?.wheelFW == Int32(PRISM_WHEEL_UNSUPPORTED), !state.wheelFirmwareSupported(mouse) {
                Text("This mouse has no onboard memory, so only Prism can correct it.")
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        Divider()
        let lines = state.wheelLines(mouse)
        SwitchRow("Scroll acceleration", isOn: Binding(get: { state.wheelLines(mouse) == 0 },
                                                         set: { state.setWheelLines(mouse, $0 ? 0 : 3) }))
        if lines > 0 {
            FieldRow("Lines per notch") {
                let value = Binding(get: { state.wheelLines(mouse) }, set: { state.setWheelLines(mouse, min(max($0, 1), 10)) })
                HStack(spacing: 6) {
                    TextField("Lines per notch", value: value, format: .number)
                        .monospacedDigit().multilineTextAlignment(.trailing).frame(width: 44)
                    Stepper("Lines per notch", value: value, in: 1...10)
                }
            }
            Text("Every notch scrolls the same distance, however fast you turn the wheel. Works while Prism runs. Needs Accessibility access.")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            Text("macOS scrolls further the faster you turn the wheel.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
