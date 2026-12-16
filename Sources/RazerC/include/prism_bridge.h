// Thin, typed C API over the vendored librazermacos driver (GPL-2.0).
// Every call is a synchronous USB control transfer: call from a background queue, one queue per device.
#ifndef PRISM_BRIDGE_H
#define PRISM_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>

typedef enum {
    PRISM_KIND_NONE = -1,
    PRISM_KIND_KEYBOARD = 0,   // keyboards + Blade laptops (keyboard driver)
    PRISM_KIND_MOUSE = 2,
    PRISM_KIND_MOUSE_DOCK = 3,
    PRISM_KIND_MOUSE_MAT = 4,
    PRISM_KIND_EGPU = 5,
    PRISM_KIND_HEADPHONE = 6,
    PRISM_KIND_ACCESSORY = 7,
} PrismKind;

typedef struct {
    uint16_t pid;
    int32_t kind;
    uint32_t location;
} PrismScanEntry;

// Zones for mice. Bit mask.
enum { PRISM_ZONE_LOGO = 1, PRISM_ZONE_SCROLL = 2, PRISM_ZONE_LEFT = 4, PRISM_ZONE_RIGHT = 8 };

/// Lists supported Razer USB devices without opening them. Returns count written.
int prism_scan(PrismScanEntry *out, int max);
/// Opens the device at a USB location ID. Returns NULL on failure.
void *prism_open(uint32_t location);
void prism_close(void *dev);
/// PID of another process holding the device exclusively (e.g. Razer Synapse / Razer macOS), else 0.
/// Its name is written to `name`. While another app owns the device it keeps overwriting our lighting.
int32_t prism_owner(uint32_t location, char *name, int32_t len);

// Hardware (on-device) effects. `kind` routes to the right driver.
void prism_hw_off(void *dev, int32_t kind);
void prism_hw_static(void *dev, int32_t kind, uint8_t r, uint8_t g, uint8_t b);
void prism_hw_spectrum(void *dev, int32_t kind);
/// colors: 0 = random, 1 or 2 colors in rgb (6 bytes)
void prism_hw_breath(void *dev, int32_t kind, int32_t ncolors, const uint8_t *rgb);
/// dir: 1 = left, 2 = right; speed: 0x10 (fast) .. 0xFF (slow)
void prism_hw_wave(void *dev, int32_t kind, int32_t dir, int32_t speed);
/// speed 1..4
void prism_hw_reactive(void *dev, int32_t kind, int32_t speed, uint8_t r, uint8_t g, uint8_t b);
/// speed 1..3, ncolors 0 (random) / 1 / 2
void prism_hw_starlight(void *dev, int32_t kind, int32_t speed, int32_t ncolors, const uint8_t *rgb);

/// Brightness 0..100.
void prism_set_brightness(void *dev, int32_t kind, int32_t pct, int32_t zones);
int32_t prism_get_brightness(void *dev, int32_t kind);

// Software frames (no flash wear: nothing is stored on the device).
/// Keyboard matrix: rgb is rows*cols*3 bytes, row-major. Only rows whose bit is set in row_mask are sent.
/// Frames are written without waiting for the device's reply.
void prism_frame_matrix(void *dev, int32_t rows, int32_t cols, const uint8_t *rgb, uint32_t row_mask);
/// Single colour for single-zone devices (mat, dock, egpu, headset, keyboard fallback).
void prism_frame_single(void *dev, int32_t kind, uint8_t r, uint8_t g, uint8_t b);
/// Mice: rgb holds 4 colours in zone order logo, scroll, left, right. Only zones in mask are written.
void prism_frame_mouse(void *dev, const uint8_t *rgb, int32_t zones);

/// Single-colour logo LED on/off (mice without RGB).
void prism_logo_led(void *dev, bool on);

// Mouse / keyboard misc
int32_t prism_battery(void *dev, int32_t kind);      // 0..100, -1 unknown
int32_t prism_charging(void *dev, int32_t kind);     // 0/1, -1 unknown
int32_t prism_get_dpi(void *dev);
void prism_set_dpi(void *dev, int32_t dpi);
int32_t prism_get_poll(void *dev);
void prism_set_poll(void *dev, int32_t hz);
// Raises a mouse or keyboard to 1000 Hz if it reads lower; never lowers. Result in *hz:
// 1000/500/125, or -1 for an extended (2000-8000 Hz) device left as it is.
// Returns 1 when done, 0 when the device refuses polling-rate commands, -1 when it didn't answer (asleep, busy).
int32_t prism_poll_raise(void *dev, int32_t *hz);

// Scroll wheel direction stored in the mouse (onboard button mapping, Razer protocol class 0x02).
// Swapping what "wheel up" (button 9) and "wheel down" (button 10) send reverses the wheel inside
// the mouse: no software needed afterwards, on any computer.
/// NO_ANSWER: the mouse didn't reply (a wireless mouse asleep or out of range). Not a verdict: ask again later.
enum { PRISM_WHEEL_NO_ANSWER = -2, PRISM_WHEEL_UNSUPPORTED = -1, PRISM_WHEEL_FACTORY = 0, PRISM_WHEEL_REVERSED = 1, PRISM_WHEEL_CUSTOM = 2 };
/// Reads the wheel mapping of the mouse's active stored profile.
int32_t prism_wheel_fw_state(void *dev);
/// Writes reversed (or factory) wheel mapping to the active stored profile and the live copy, then verifies.
/// Returns 0 on success.
int32_t prism_wheel_fw_set(void *dev, bool reversed);

// Private CoreGraphics / IOKit SPI used for smooth-scroll reversal (same calls as Scroll Reverser).
/// Returns the HID sender id of a scroll event, or 0.
uint64_t prism_scroll_sender(CGEventRef event);
/// Multiplies the IOHID scroll values carried by the event (needed for smooth scrolling apps).
void prism_scroll_scale_hid(CGEventRef event, double vmul, double hmul);

#endif
