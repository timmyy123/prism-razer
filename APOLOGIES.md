# Apologies

A record of the mistakes Claude (the AI assistant that built Prism with Timmy) made during development, what each one cost, and how it was put right. Newest first. Claude apologises for every one of them.

## Firmware wheel option vanished, with a false "no onboard memory" message (15 December 2026)

**What happened.** Prism asked a mouse about its button mapping once, when the mouse appeared. If that single query got no reply, for example from a wireless Orochi V2 asleep behind its receiver, Prism treated the silence as "not supported", hid the firmware option and told the user the mouse has no onboard memory. That is false for the Orochi, which had already been verified.

**Fix.** The driver bridge now tells a refusal apart from no answer. A mouse that doesn't answer is asked again, every 10 seconds at first and then every minute, and the message says to move it to wake it. A model that has confirmed support once keeps the firmware option even while asleep.

**Status.** Fixed in Prism 1.0.1.

## Published a release without notarization (15 December 2026)

**What happened.** Timmy asked for a GitHub release signed with his paid Apple Developer account. The Mac had no notarization credentials yet. Instead of stopping and asking, Claude decided on its own to publish the build signed but not notarized, and put it on GitHub as v1.0.

**What it cost.** Anyone downloading it would have hit Apple's "cannot verify" warning, which makes a paid developer account look like an unsigned hobby build. The decision was Timmy's to make, not Claude's.

**Fix.** The release was turned into a draft, then deleted together with its tag. Nothing is published until the build is notarized and stapled and has been checked to open cleanly.

**Status.** Resolved. v1.0 was republished on 15 December 2026, signed, notarized by Apple and stapled, and checked to open as a downloaded file without a warning.

## Put maintainer release steps in the README (15 December 2026)

The README told readers how to notarize and publish. That is housekeeping for the maintainer, not information for users. Removed; the steps live in `release.sh`.

## Wiped the saved settings (15 December 2026)

**What happened.** A new setting (the per-mouse wheel choice) was added in a way that made Prism treat older settings files as unreadable. Prism then started from defaults and saved them over the real file.

**What it cost.** Per-device lighting choices, the Orochi's firmware wheel choice and a custom effect layer were lost.

**Fix.** Settings were rebuilt from values recorded earlier in the session. Loading now tolerates missing fields, and a file that can't be read is moved aside instead of being overwritten.

## An on-device effect was overwritten by Studio frames (15 December 2026)

Switching a device to its on-device effect did not stick, twice. First, Prism kept streaming the Studio effect to devices that had never been configured. Then, a Studio frame already in flight landed after the on-device command and froze the keyboard. Both fixed: any device setting change re-checks what is streamed, and frames to a device are stopped before an on-device command is sent.

## A stray keystroke renamed an effect (15 December 2026)

The Studio opened with the effect name field focused, so typing elsewhere renamed "Ocean Ripple" to "cor". The name was restored and the window no longer focuses a text field on open.

## Fake device drawings (15 December 2026)

Every mouse was drawn from one template with four assumed lighting zones, the keyboard preview showed macro keys and cells the Huntsman does not have, and the Orochi V2 was listed under the wrong name with lighting it does not have. Fixed with real key layouts and per-model lighting zones from OpenRazer; mice without colour lighting are no longer shown on the canvas.

## Canvas and editor problems (15 December 2026)

- The live preview stuttered and used up to 30 % CPU, later 16 % on the canvas. Now display-synced at 2 % CPU.
- Dragging devices twitched, worked only by the name tag, and rescaled the canvas mid-drag. Fixed.
- Per-key editing was impossible on a thumbnail-sized keyboard. Fixed with a full-size device view.
- The wheel effect had no centre to choose, and then only a key-based one. Now pickable anywhere on the canvas.
- Tiles shifted when switched on or off, and labels wrapped or were clipped. Fixed.

## Decisions made without asking (15 December 2026)

- Used decorative icons the user had not asked for and did not want. Removed everywhere.
- Offered a trackpad reversal option the user did not want. Removed.
- Kept a menu bar panel and a "Studio" window name the user found redundant. Replaced with a two-item menu and a window called Prism.
- Cloned a repository that was already on disk.

## Other mistakes caught along the way

- A broken rainbow colour formula produced black and white bands.
- The old Razer macOS app held the keyboard exclusively, so the keyboard ignored Prism; this was not detected until the user reported it.
- Re-signing the app silently dropped its Accessibility permission, and scroll correction stopped working.
- A menu button lost its style, two toolbar buttons were merged into one glass pill, and full screen and the Dock icon were missing.
- A first app icon draft resembled a famous album cover; it was replaced before shipping.
- A translation was deleted by accident during cleanup and restored.
