# Prism

A native macOS menu-bar app for Razer peripherals: layered lighting effects you can edit, on-device effects, DPI and battery, and mouse-wheel correction in software or inside the mouse itself. Written in Swift and C. No Electron, no web view, no analytics, no crash reporting. Prism only goes online when you open the Chroma Gallery page.

Built on the device protocol and device list from [1kc/razer-macos](https://github.com/1kc/razer-macos) (librazermacos, from OpenRazer) and the scroll-reversal technique from [pilotmoon/Scroll-Reverser](https://github.com/pilotmoon/Scroll-Reverser).

## Download

| Build | Size | Link (always the newest release) |
|---|---|---|
| Apple silicon (arm64) | 1.0 MB DMG | [llmhub.com.au/prism/download/arm64](https://llmhub.com.au/prism/download/arm64) |
| Intel (x64) | 1.0 MB DMG | [llmhub.com.au/prism/download/x64](https://llmhub.com.au/prism/download/x64) |
| Universal (both) | 1.5 MB DMG | [llmhub.com.au/prism/download](https://llmhub.com.au/prism/download) |

Each single-architecture DMG is about 1 MB. Every release on the [Releases page](https://github.com/timmyy123/prism-razer/releases) has `Prism-<version>-arm64.dmg`, `Prism-<version>-x64.dmg`, `Prism-<version>-universal.dmg` and a `SHA256SUMS.txt`. All are signed with a Developer ID and notarized by Apple.

Requires macOS 26 or later.

## What makes Prism different

- **Corrects the mouse wheel inside the mouse.** On Razer mice with onboard memory, "REAL-NATURAL (firmware)" swaps what the mouse's own firmware sends for wheel up and wheel down, in its stored profile. After that nothing runs on the Mac: no event hook, no permission, no app. It survives unplugging, and one click restores the factory setting.
- **Opinionated scrolling.** Apple's default mouse direction (it calls it "natural") is ANTI-HUMAN, so every mouse wheel scrolls REAL-NATURAL from the first launch. Trackpads stay exactly as Apple ships them, and there is deliberately no switch to reverse them.
- **Polling rate is always the highest.** It is not a setting: any mouse or keyboard reading below 1000 Hz is raised to 1000 Hz when it connects, and nothing is ever lowered (2000 to 8000 Hz devices are left alone). The device page shows the rate and says so.
- **Nothing runs in the background.** No timers and no polling. Devices are found through IOKit notifications; a sleeping wireless mouse is asked again on its next use; battery is read when you open its page; Synapse holding a device is re-checked when an app quits.
- **Simple lighting runs in the device's firmware at 0 % CPU.** Prism only renders effects the hardware can't do itself.

## Features

- **Studio effects**, rendered by Prism and streamed to the device as custom frames. Stack any number of layers, each with its own colours, speed, angle, opacity and blend mode (normal, add, multiply, screen, lighten): static, breathing, spectrum cycle, wave, gradient, wheel, starlight, fire, reactive (key press), ripple (key press), custom paint. Each layer can be limited to keys you pick on the preview.
- **Import Chroma Studio effects** from Razer Synapse 3 and Synapse 4 (`.ChromaEffects` files): open one or drop it on the sidebar, and its layers, colours, speeds and key selections become an editable Prism effect. Layer types Prism has no equivalent for are left out, and Prism tells you which.
- **Chroma Gallery**: browse the community profiles on [razerchroma.gallery](https://razerchroma.gallery/) inside Prism, search them, filter by Synapse version or by the devices you own, and import one with a click. The page is native, not a web view; profiles are loaded from the site when you open it.
- **Real key layout preview** for full-size and tenkeyless boards (macro-key boards included). Effects use the physical key positions.
- **One effect, every device**: the same effect drives keyboards (per key), mice (logo, wheel and side zones) and single-zone devices. Ripples travel from the keyboard to the mouse.
- **Firmware offload**: when the active effect is something the device can run itself, Prism hands it to the firmware and uses 0 % CPU.
- **On-device effects** (static, breathing, spectrum, wave, reactive, starlight) per device: zero CPU, and they keep going after Prism quits.
- **Mouse wheel, per mouse**: ANTI-HUMAN (macOS), REAL-NATURAL (software) or REAL-NATURAL (firmware). Mice without onboard memory get the first two.
- **Scroll acceleration switch, per mouse**: turn it off and every notch scrolls the same distance (1 to 10 lines), however fast you spin.
- **Mice**: DPI with saved stages, battery and charging state, polling rate shown (always the highest).
- **Hot-plug**: devices appear and disappear as you plug them; settings are remembered per model.
- **Takes control back** from Razer Synapse and Razer macOS: if another app holds a device exclusively, Prism says so and offers to quit it.
- **7 languages**: English, Español, Português (Brasil), Français, Deutsch, Русский, Italiano. Follows the system language, or pick one for Prism alone in Settings.
- Liquid Glass UI.

147 devices are known by name (keyboards, Blade laptops, mice, mats, docks, headsets, accessories, eGPU).

## Benchmarks

Measured on an Apple M1 Pro (32 GB), macOS 27.3, with a Razer Orochi V2 and a Razer Huntsman attached.

### Scroll correction: Prism vs Scroll Reverser

Both apps set the same way: reverse the Orochi V2, 3 lines per notch. A test hook at the very start of the macOS input pipeline stamped every wheel notch with the time and its direction; a listener after every app's hook read the stamp. That gives the delay each app adds and confirms it really reversed the notch (both reversed every one). Two interleaved rounds of about 250 real notches per app, with a no-app baseline in each round.

| | Delay added per notch (median) | CPU per notch | Memory |
|---|---|---|---|
| **Prism** | **0.21 to 0.23 ms** | **0.17 to 0.18 ms** | **17 MB** |
| Scroll Reverser | 0.27 to 0.28 ms | 1.1 to 2.1 ms | 30 MB |

- The delay is the same to the eye: a 1000 Hz mouse only reports every 1 ms. The slowest 1 % of notches take about 5 ms even with no app hooked in, so that is macOS, not either app.
- Prism uses 6 to 12 times less CPU per notch. Its hook runs on its own real-time thread, so windows and lighting never delay a scroll.
- CPU per notch is each app's CPU time while scrolling, minus its own idle rate, divided by the notches.

### Idle and startup

Settled is 30 s with the wheel untouched. Startup is the first 5 s after launch.

| | Settled CPU | Settled wakeups | Startup CPU | Startup wakeups |
|---|---|---|---|---|
| **Prism** | **0 ms/s** | **0 /s** | **0.75 ms/s** | **2.8 /s** |
| Scroll Reverser | 0.29 ms/s | 0.17 /s | 6.4 ms/s | 20.8 /s |

### Firmware vs software wheel correction

On the Orochi V2, with the firmware swap active the mouse sends wheel notches no faster than one per 14 ms. With software correction it sends them as fast as one per 7.9 ms. The median gap is the same (about 20 ms), so normal scrolling feels identical, but very fast spins feel smoother in software mode.

### Lighting

Each app ran on its own (Razer apps fight over the devices), settled for 12 s, then was sampled once a second for 30 s with no window on screen unless stated. CPU is the mean `top` reading; RAM is the physical footprint, summed over all of an app's processes. Re-run with `Tools/bench.sh` (it uses a throwaway settings file, yours is not touched).

| App and state | CPU | RAM | Processes |
|---|---|---|---|
| **Prism**: static colour | 0.0 % | 16 MB | 1 |
| **Prism**: rainbow wave | 0.0 % | 17 MB | 1 |
| **Prism**: fire, a custom effect streamed at 30 fps | 1.6 % | 17 MB | 1 |
| **Prism**: fire, Studio window open (live preview) | 6.0 % | 52 MB | 1 |
| Razer macOS (Electron), its saved effect, window closed | 0.1 % | 131 MB | 4 |

- **Firmware effects.** When the active effect is one layer the device can run itself (static, spectrum, horizontal rainbow wave, breathing, reactive, starlight), Prism sends one command and the firmware animates it: no timer, no USB traffic.
- **Streamed effects.** Anything firmware can't do is rendered by Prism and sent as custom frames. Rendering 132 LEDs takes microseconds; the 1.6 % is USB traffic. Frame packets are written without waiting for the device's reply, only keyboard rows that changed are sent, and nothing is sent when a frame is identical to the last one.

## Build and run

Requirements: macOS 26 or later, Xcode command-line tools (Swift 6).

```bash
./build.sh install
```

This builds for this Mac's chip at low priority on half the cores, installs to `/Applications/Prism.app` and launches it. Run it from `/Applications`: that is the copy macOS grants permissions to and the one "Launch at login" registers. `UNIVERSAL=1 ./build.sh` builds for Apple silicon and Intel.

`build.sh` signs with the first "Developer ID Application" identity in your keychain (or `SIGN_ID=…`), falling back to ad hoc. macOS ties Accessibility and Input Monitoring grants to the signature: with a fixed identity they survive rebuilds, with ad hoc they are lost every time.

`NOTARY_PROFILE=<keychain profile> ./release.sh` builds the three notarized DMGs into `build/`.

Opening `Prism.app` again (Finder, Spotlight), or launching with `--studio`, opens the Studio window; `--settings` opens Settings; `--device "Name"` opens a device's page.

### Permissions

| Feature | Permission | Asked when |
|---|---|---|
| REAL-NATURAL (software), scroll acceleration off | Accessibility | a mouse uses it; REAL-NATURAL (software) is the default |
| Reactive and ripple layers | Input Monitoring | the active effect has one, and a device shows Studio effects |

Neither is requested otherwise, and the event hooks only exist while a feature needs them. A mouse corrected in its own firmware needs no permission at all.

### Quit Razer Synapse and Razer macOS first

Those apps open the devices exclusively and keep rewriting the lighting. Prism shows a banner with a Quit button; once the other app is gone, Prism re-applies everything.

## How it is built

| Part | Language | Notes |
|---|---|---|
| USB HID driver | C | Vendored librazermacos (`Sources/RazerC/vendor`), compiled `-Os` |
| Bridge | C | `prism_bridge.c`: typed API, device discovery, exclusive-owner check, wheel firmware, polling rate |
| Effects engine | Swift + SIMD | One timer on one queue, only while an effect animates; buffers allocated once per device, frame diffing |
| Devices and input | Swift | IOKit hot-plug notifications, CGEvent taps (scroll on a real-time thread) |
| UI | SwiftUI + AppKit + Core Animation | Live preview is plain `CALayer`s: one colour change per LED per frame |

About 4,000 lines of Swift plus the C driver. Settings live in one JSON file, `~/Library/Application Support/Prism/config.json`.

When a device is unplugged its USB handle and work queue are released, the render timer stops if no device still needs it, and the key listener goes if nothing uses it. With nothing attached, Prism is the menu-bar item and nothing else. Plugging a device back in re-applies its saved settings and resumes the active effect.

## Files

```
Sources/RazerC/        C driver (vendored) + prism_bridge.c / .h
Sources/Prism/         Swift app
  Engine.swift         layered effect renderer
  Device.swift         device handles, hot-plug
  Input.swift          key listener, scroll reverser, key map
  KeyboardLayout.swift physical key geometry → LED matrix cells
  DeviceCatalog.swift  generated from razer-macos device JSON (Tools/gen_catalog.swift)
Resources/*.lproj      translations (generated by Tools/gen_locales.swift; the build fails if a UI string has no translation)
Tools/                 catalog generator, icon renderer, lighting benchmark, locale generator
build.sh               builds build/Prism.app
release.sh             signed and notarized DMGs (universal, arm64, x64)
```

## License

GPL-2.0, like the librazermacos driver it includes.
