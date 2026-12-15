# Prism

A native macOS menu-bar app for Razer peripherals: Chroma-style layered lighting effects you can edit, on-device effects, DPI / polling rate / battery for mice, and mouse-wheel correction, in software or inside the mouse itself. Written in Swift and C. No Electron, no web view, no analytics, no crash reporting, no network code.

Built on the device protocol and device list from [1kc/razer-macos](https://github.com/1kc/razer-macos) (librazermacos, from OpenRazer) and the scroll-reversal technique from [pilotmoon/Scroll-Reverser](https://github.com/pilotmoon/Scroll-Reverser).

## What makes Prism different

- **Corrects the mouse wheel inside the mouse.** On Razer mice with onboard memory, "REAL-NATURAL (firmware)" rewrites what the mouse's own firmware sends for wheel up and wheel down, in its stored profile. After that nothing runs on the Mac, so it has 0 overhead: no event tap, no permission, no app. It survives unplugging, and one click restores the factory setting. We haven't found another tool, Synapse included, that offers this.
- **Opinionated scrolling, and no trackpad option.** Apple's default mouse direction (it calls it "natural") is ANTI-HUMAN, so every mouse wheel scrolls REAL-NATURAL from the first launch. Trackpads stay exactly as Apple ships them, and Prism deliberately has no switch to reverse them: a reversed trackpad is just as anti-human.
- **Simple lighting runs in the device's firmware at 0 % CPU.** Prism only renders effects the hardware can't do itself.
- **Native and small.** Swift and C, 17 MB of memory, no analytics, no crash reporting, no network code.

## Features

- **Studio effects**, rendered by Prism and streamed to the device as custom frames. Stack any number of layers, each with its own colours, speed, angle, opacity and blend mode (normal, add, multiply, screen, lighten):
  static, breathing, spectrum cycle, wave, gradient, wheel, starlight, fire, reactive (key press), ripple (key press), custom paint.
  Each layer can be limited to a set of keys you pick on the preview, like Chroma Studio.
- **Real key layout preview** for full-size and tenkeyless boards (macro-key boards included): what you see is the keyboard you have, and effects use the physical key positions.
- **One effect, every device**: the same effect drives keyboards (per key), mice (logo / wheel / side zones) and single-zone devices. Ripples travel from the keyboard to the mouse.
- **Firmware offload**: when the active effect is something the device can run itself, Prism hands it to the firmware and uses 0 % CPU. Only effects firmware can't do are streamed.
- **On-device effects** (static, breathing, spectrum, wave, reactive, starlight) can also be picked per device: they cost zero CPU and keep going after Prism quits.
- **Mice**: DPI with saved stages, polling rate (125 / 500 / 1000 Hz), battery and charging state.
- **Mouse wheel direction per mouse**: ANTI-HUMAN (macOS), REAL-NATURAL (software: Prism corrects it while running) or REAL-NATURAL (firmware: stored in the mouse, 0 overhead, works without Prism). Mice without onboard memory get the first two; other brands follow the global switch. Smooth scrolling is kept. Trackpads are never touched.
- **Hot-plug**: devices appear and disappear as you plug them; settings are remembered per model.
- **Takes control back** from Razer Synapse / Razer macOS: if another app holds a device exclusively, Prism says so and offers to quit it.
- **Settings window** (menu bar → Settings…): launch at login, app language, frame rate, scroll reversal, privacy and credits.
- **7 languages**: English, Español, Português (Brasil), Français, Deutsch, Русский, Italiano. Follows the system language, or pick one for Prism alone in Settings.
- Liquid Glass UI on macOS 26+.

147 devices are known by name (keyboards, Blade laptops, mice, mats, docks, headsets, accessories, eGPU).

## Build and run

Requirements: macOS 26 or later, Xcode command-line tools (Swift 6).

```bash
./build.sh install
```

This builds, installs to `/Applications/Prism.app` and launches it. Run it from `/Applications`: that is the copy macOS grants permissions to and the one "Launch at login" registers.

Opening `Prism.app` again (Finder / Spotlight), or launching with `--studio`, opens the Studio window; `--settings` opens Settings.

`build.sh` produces a universal (Apple silicon + Intel) app. It signs with the first "Developer ID Application" identity in your keychain (or `SIGN_ID=…`), falling back to ad hoc. macOS ties Accessibility / Input Monitoring grants to the signature: with a fixed identity they survive rebuilds, with ad hoc they are lost every time. If scroll reversal stops working after switching signatures, add `/Applications/Prism.app` again under System Settings → Privacy & Security → Accessibility.

### Permissions

| Feature | Permission | Asked when |
|---|---|---|
| Wheel correction in software ("REAL-NATURAL (software)") | Accessibility | a mouse uses it; it is the default |
| Reactive / ripple layers | Input Monitoring | the active effect has one, and a device is in studio mode |

Neither is requested otherwise, and the event taps only exist while a feature needs them. A mouse corrected in its own firmware needs no permission at all.

### Quit Razer Synapse / Razer macOS first

Those apps open the devices exclusively and keep rewriting the lighting. Prism detects this and shows a banner with a Quit button; once the other app is gone, Prism re-applies everything.

## How it is built

| Part | Language | Notes |
|---|---|---|
| USB HID driver | C | Vendored librazermacos (`Sources/RazerC/vendor`), compiled `-Os` |
| Bridge | C | `prism_bridge.c`: typed API, device discovery, exclusive-owner check, scroll SPI |
| Effects engine | Swift + SIMD | One timer on one queue, buffers allocated once per device, frame diffing, sleeps when nothing moves |
| Devices / input | Swift | IOKit hot-plug notifications, CGEvent taps |
| UI | SwiftUI + AppKit + Core Animation | Live preview is plain `CALayer`s: one colour change per LED per frame, no layout, no drawing |

About 3,000 lines of Swift plus the C driver. The app bundle is 1.7 MB.

Settings live in one JSON file, `~/Library/Application Support/Prism/config.json`.

## Benchmarks

Measured on an Apple M1 Pro (32 GB), macOS 27.3, Razer Huntsman attached. Each app ran on its own (Razer apps fight over the devices), settled for 12 s, then was sampled once a second for 30 s with no window on screen unless stated. CPU is the mean `top` reading, summed over all of an app's processes; RAM is the physical footprint (Activity Monitor's "Memory"), summed the same way. Re-run with `Tools/bench.sh` (it uses a throwaway settings file, yours is not touched).

| App / state | CPU | RAM | Processes |
|---|---|---|---|
| **Prism**: static colour | 0.0 % | 16 MB | 1 |
| **Prism**: rainbow wave | 0.0 % | 17 MB | 1 |
| **Prism**: fire, a custom effect streamed at 30 fps | 1.6 % | 17 MB | 1 |
| **Prism**: fire, Studio window open (live preview) | 6.0 % | 52 MB | 1 |
| **Prism**: lighting off, scroll reversal only | 0.1 % | 18 MB | 1 |
| Razer macOS 0.4.10 (Electron), its saved effect, window closed | 0.1 % | 131 MB | 4 |
| Scroll Reverser 2.1.1, idle | 0.0 % | 14 MB | 1 |

On disk: Prism 1.7 MB, Razer macOS 362 MB, Scroll Reverser 3.9 MB.

Replacing both apps with Prism: **145 MB across 5 processes becomes 17 MB in one.**

### How Prism stays at 0 %

Lighting works the way Razer Synapse splits it:

- **Firmware effects.** When the active effect is one layer the device can run itself (static, spectrum, horizontal rainbow wave, breathing, reactive, starlight), Prism sends one command and the device's firmware animates it. No timer, no USB traffic, 0 % CPU, same as the reference apps.
- **Streamed effects.** Anything firmware can't do (layer stacks, per-key selections, gradients, wheel, fire, ripple, painted keys) is rendered by Prism and sent as custom frames, like Synapse's Chroma Studio. Rendering 132 LEDs takes microseconds; the 1.6 % is USB traffic. To keep it low, frame packets are written without waiting for the device's reply, only keyboard rows that changed are sent, and nothing is sent when a frame is identical to the last one.

### Notes

- Razer macOS was measured with whatever effect it had saved, an on-device one. It has no equivalent of the streamed custom effects.
- The Studio's live preview is composited by the GPU (one Core Animation layer per key); the CPU only hands it new colours. The window costs ~35 MB while open; macOS keeps part of those UI caches after it closes.
- An earlier build streamed every effect, including plain waves: 2.1 % CPU for a wave on keyboard + mouse. Moving simple effects to firmware took that to 0.0 %.
- Scroll reversal costs nothing at rest in either app; per-event cost under heavy scrolling was not measured.

## What happens when a device is unplugged

Prism listens for USB attach / detach from IOKit, so nothing polls. When a device goes away:

- its USB handle is closed and its work queue is released;
- the render timer stops if no device is left in studio mode (and the Studio preview is closed);
- the key listener used by reactive / ripple layers is removed if no studio device needs it;
- the battery check skips it.

Plugging it back in reopens it, re-applies its saved settings (brightness, DPI, polling rate, on-device effect) and resumes the active effect. No action needed.

Checked live on the test machine, Huntsman + Orochi animating a wave:

| | CPU | Threads | RAM |
|---|---|---|---|
| Both plugged in | 1.9 % | 7 | 16 MB |
| Both unplugged | 0.0 % | 3 | 18 MB |
| Keyboard plugged back in | 2.0 % | 5 | 18 MB |

With nothing attached the render queue and device queues are gone entirely (no samples on them). What remains is the menu-bar item and a two-minute battery timer that has nothing to do.

## Files

```
Sources/RazerC/        C driver (vendored) + prism_bridge.c / .h
Sources/Prism/         Swift app
  Engine.swift         layered effect renderer
  Device.swift         device handles, hot-plug
  Input.swift          key listener, scroll reverser, key map
  KeyboardLayout.swift physical key geometry → LED matrix cells
  DeviceCatalog.swift  generated from razer-macos device JSON (Tools/gen_catalog.py)
Resources/*.lproj      translations (generated by Tools/gen_locales.py; the build fails if a UI string has no translation)
Tools/                 catalog generator, icon renderer, benchmark script, locale generator
build.sh               builds build/Prism.app
release.sh             signed (and notarized) DMG for distribution
```
