#include "prism_bridge.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <IOKit/IOCFPlugIn.h>

#include "razerdevice.h"
#include "razercommon.h"
#include "razerchromacommon.h"

// Defined (non-static) in razerdevice.c / razerkbd_driver.c but not exported by its header.
bool is_razer_device(IOUSBDeviceInterface **dev);
bool is_keyboard(IOUSBDeviceInterface **dev);
bool is_mouse(IOUSBDeviceInterface **dev);
bool is_mouse_dock(IOUSBDeviceInterface **dev);
bool is_mouse_mat(IOUSBDeviceInterface **dev);
bool is_egpu(IOUSBDeviceInterface **dev);
bool is_headphone(IOUSBDeviceInterface **dev);
bool is_accessory(IOUSBDeviceInterface **dev);

typedef IOUSBDeviceInterface **Dev;

static int32_t kind_of(Dev dev) {
    if (is_keyboard(dev) || is_blade_laptop(dev)) return PRISM_KIND_KEYBOARD;
    if (is_mouse(dev)) return PRISM_KIND_MOUSE;
    if (is_mouse_dock(dev)) return PRISM_KIND_MOUSE_DOCK;
    if (is_mouse_mat(dev)) return PRISM_KIND_MOUSE_MAT;
    if (is_egpu(dev)) return PRISM_KIND_EGPU;
    if (is_headphone(dev)) return PRISM_KIND_HEADPHONE;
    if (is_accessory(dev)) return PRISM_KIND_ACCESSORY;
    return PRISM_KIND_NONE;
}

/// Iterates Razer USB devices. For each, calls fn with an un-opened interface; fn returns true to keep it.
static void each_razer(bool (*fn)(Dev, void *), void *ctx) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) return;
    int32_t vendor = USB_VENDOR_ID_RAZER;
    CFNumberRef v = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &vendor);
    // IOUSBHostDevice applies USB matching rules (vendor alone never matches), so use generic property matching.
    CFMutableDictionaryRef props = CFDictionaryCreateMutable(kCFAllocatorDefault, 1, &kCFTypeDictionaryKeyCallBacks,
                                                             &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(props, CFSTR(kUSBVendorID), v);
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), props);
    CFRelease(props);
    CFRelease(v);

    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter) != KERN_SUCCESS) return;
    io_service_t svc;
    while ((svc = IOIteratorNext(iter))) {
        IOCFPlugInInterface **plug = NULL;
        SInt32 score;
        kern_return_t kr = IOCreatePlugInInterfaceForService(svc, kIOUSBDeviceUserClientTypeID,
                                                             kIOCFPlugInInterfaceID, &plug, &score);
        IOObjectRelease(svc);
        if (kr != KERN_SUCCESS || !plug) continue;
        Dev dev = NULL;
        HRESULT hr = (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev);
        (*plug)->Release(plug);
        if (hr || !dev) continue;
        if (!is_razer_device(dev) || !fn(dev, ctx)) (*dev)->Release(dev);
    }
    IOObjectRelease(iter);
}

typedef struct { PrismScanEntry *out; int max; int n; } ScanCtx;

static bool scan_one(Dev dev, void *p) {
    ScanCtx *c = p;
    int32_t k = kind_of(dev);
    if (k == PRISM_KIND_NONE || c->n >= c->max) return false;
    UInt16 pid = 0; UInt32 loc = 0;
    (*dev)->GetDeviceProduct(dev, &pid);
    (*dev)->GetLocationID(dev, &loc);
    c->out[c->n++] = (PrismScanEntry){ .pid = pid, .kind = k, .location = loc };
    return false; // release
}

int prism_scan(PrismScanEntry *out, int max) {
    ScanCtx c = { out, max, 0 };
    each_razer(scan_one, &c);
    return c.n;
}

typedef struct { uint32_t loc; Dev found; } OpenCtx;

static bool open_one(Dev dev, void *p) {
    OpenCtx *c = p;
    if (c->found) return false;
    UInt32 loc = 0;
    (*dev)->GetLocationID(dev, &loc);
    if (loc != c->loc) return false;
    if ((*dev)->USBDeviceOpen(dev) != kIOReturnSuccess) {
        // Another process holds it exclusively. Control transfers on the default pipe still work unopened.
    }
    c->found = dev;
    return true; // keep
}

void *prism_open(uint32_t location) {
    OpenCtx c = { location, NULL };
    each_razer(open_one, &c);
    return c.found;
}

int32_t prism_owner(uint32_t location, char *name, int32_t len) {
    if (name && len > 0) name[0] = 0;
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    if (!match) return 0;
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &iter) != KERN_SUCCESS) return 0;
    int32_t owner = 0;
    io_service_t svc;
    while ((svc = IOIteratorNext(iter))) {
        CFTypeRef locRef = IORegistryEntryCreateCFProperty(svc, CFSTR(kUSBDevicePropertyLocationID), kCFAllocatorDefault, 0);
        uint32_t loc = 0;
        if (locRef && CFGetTypeID(locRef) == CFNumberGetTypeID()) CFNumberGetValue(locRef, kCFNumberSInt32Type, &loc);
        if (locRef) CFRelease(locRef);
        if (loc == location) {
            // Set by IOUSBHostFamily while a process holds the device open exclusively: "pid 123, Name".
            CFTypeRef o = IORegistryEntryCreateCFProperty(svc, CFSTR("UsbExclusiveOwner"), kCFAllocatorDefault, 0);
            char buf[256] = {0};
            if (o && CFGetTypeID(o) == CFStringGetTypeID() && CFStringGetCString(o, buf, sizeof buf, kCFStringEncodingUTF8)) {
                int pid = 0;
                if (sscanf(buf, "pid %d", &pid) == 1 && pid != getpid()) {
                    owner = pid;
                    const char *comma = strchr(buf, ',');
                    if (name && len > 0) snprintf(name, (size_t)len, "%s", comma ? comma + 2 : buf);
                }
            }
            if (o) CFRelease(o);
        }
        IOObjectRelease(svc);
        if (loc == location) break;
    }
    IOObjectRelease(iter);
    return owner;
}

void prism_close(void *p) {
    Dev dev = p;
    if (!dev) return;
    (*dev)->USBDeviceClose(dev);
    (*dev)->Release(dev);
}

// MARK: - Hardware effects

void prism_hw_off(void *p, int32_t kind) {
    Dev d = p;
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_none(d, "1", 1); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_logo_mode_none(d, "1", 1); razer_attr_write_scroll_mode_none(d, "1", 1);
        razer_attr_write_left_mode_none(d, "1", 1); razer_attr_write_right_mode_none(d, "1", 1); break;
    case PRISM_KIND_MOUSE_DOCK: razer_mouse_dock_attr_write_mode_none(d, "1", 1); break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_mode_none(d, "1", 1); break;
    case PRISM_KIND_EGPU: razer_egpu_attr_write_mode_none(d, "1", 1); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_none(d, "1", 1); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_mode_none(d, "1", 1); break;
    }
}

void prism_hw_static(void *p, int32_t kind, uint8_t r, uint8_t g, uint8_t b) {
    Dev d = p;
    const char buf[3] = { (char)r, (char)g, (char)b };
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_static(d, buf, 3); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_logo_mode_static(d, buf, 3); razer_attr_write_scroll_mode_static(d, buf, 3);
        razer_attr_write_left_mode_static(d, buf, 3); razer_attr_write_right_mode_static(d, buf, 3); break;
    case PRISM_KIND_MOUSE_DOCK: razer_mouse_dock_attr_write_mode_static(d, buf, 3); break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_mode_static(d, buf, 3); break;
    case PRISM_KIND_EGPU: razer_egpu_attr_write_mode_static(d, buf, 3); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_static(d, buf, 3); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_mode_static(d, buf, 3); break;
    }
}

void prism_hw_spectrum(void *p, int32_t kind) {
    Dev d = p;
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_spectrum(d, "1", 1); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_logo_mode_spectrum(d, "1", 1); razer_attr_write_scroll_mode_spectrum(d, "1", 1);
        razer_attr_write_left_mode_spectrum(d, "1", 1); razer_attr_write_right_mode_spectrum(d, "1", 1); break;
    case PRISM_KIND_MOUSE_DOCK: razer_mouse_dock_attr_write_mode_spectrum(d, "1", 1); break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_mode_spectrum(d, "1", 1); break;
    case PRISM_KIND_EGPU: razer_egpu_attr_write_mode_spectrum(d, "1", 1); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_spectrum(d, "1", 1); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_mode_spectrum(d, "1", 1); break;
    }
}

void prism_hw_breath(void *p, int32_t kind, int32_t ncolors, const uint8_t *rgb) {
    Dev d = p;
    char buf[6] = { '1', 0, 0, 0, 0, 0 };
    int count = 1;
    if (ncolors >= 1 && rgb) { count = ncolors >= 2 ? 6 : 3; memcpy(buf, rgb, (size_t)count); }
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_breath(d, buf, count); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_logo_mode_breath(d, buf, (size_t)count); razer_attr_write_scroll_mode_breath(d, buf, (size_t)count);
        razer_attr_write_left_mode_breath(d, buf, (size_t)count); razer_attr_write_right_mode_breath(d, buf, (size_t)count); break;
    case PRISM_KIND_MOUSE_DOCK: razer_mouse_dock_attr_write_mode_breath(d, buf, (size_t)count); break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_mode_breath(d, buf, (size_t)count); break;
    case PRISM_KIND_EGPU: razer_egpu_attr_write_mode_breath(d, buf, (size_t)count); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_breath(d, buf, (size_t)count); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_mode_breath(d, buf, (size_t)count); break;
    }
}

void prism_hw_wave(void *p, int32_t kind, int32_t dir, int32_t speed) {
    Dev d = p;
    const char *s = dir == 2 ? "2" : "1";
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_wave(d, s, 0, speed); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_logo_mode_wave(d, s, 0); razer_attr_write_scroll_mode_wave(d, s, 0);
        razer_attr_write_left_mode_wave(d, s, 0); razer_attr_write_right_mode_wave(d, s, 0); break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_mode_wave(d, s, 0); break;
    case PRISM_KIND_EGPU: razer_egpu_attr_write_mode_wave(d, s, 0); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_wave(d, s, 0, speed); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_mode_wave(d, s, 0, speed); break;
    default: prism_hw_spectrum(p, kind); break;
    }
}

void prism_hw_reactive(void *p, int32_t kind, int32_t speed, uint8_t r, uint8_t g, uint8_t b) {
    Dev d = p;
    const char buf[4] = { (char)speed, (char)r, (char)g, (char)b };
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_reactive(d, buf, 4); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_logo_mode_reactive(d, buf, 4); razer_attr_write_scroll_mode_reactive(d, buf, 4);
        razer_attr_write_left_mode_reactive(d, buf, 4); razer_attr_write_right_mode_reactive(d, buf, 4); break;
    default: prism_hw_static(p, kind, r, g, b); break;
    }
}

void prism_hw_starlight(void *p, int32_t kind, int32_t speed, int32_t ncolors, const uint8_t *rgb) {
    Dev d = p;
    char buf[7] = { (char)speed, 0, 0, 0, 0, 0, 0 };
    int count = 1;
    if (ncolors >= 1 && rgb) { int n = ncolors >= 2 ? 6 : 3; memcpy(buf + 1, rgb, (size_t)n); count = n + 1; }
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_starlight(d, buf, count); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_starlight(d, buf, (size_t)count); break;
    default: prism_hw_breath(p, kind, ncolors, rgb); break;
    }
}

void prism_set_brightness(void *p, int32_t kind, int32_t pct, int32_t zones) {
    Dev d = p;
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    unsigned char b255 = (unsigned char)(pct * 255 / 100);
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_set_brightness(d, (ushort)pct, 1); break;
    case PRISM_KIND_MOUSE:
        razer_attr_write_matrix_brightness(d, b255);
        if (zones & PRISM_ZONE_LOGO) razer_attr_write_logo_led_brightness(d, b255);
        if (zones & PRISM_ZONE_SCROLL) razer_attr_write_scroll_led_brightness(d, b255);
        if (zones & PRISM_ZONE_LEFT) razer_attr_write_left_led_brightness(d, b255);
        if (zones & PRISM_ZONE_RIGHT) razer_attr_write_right_led_brightness(d, b255);
        break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_set_brightness(d, (ushort)pct, 1); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_set_brightness(d, (ushort)pct, 1); break;
    }
}

int32_t prism_get_brightness(void *p, int32_t kind) {
    Dev d = p;
    switch (kind) {
    case PRISM_KIND_KEYBOARD: return razer_attr_read_set_brightness(d);
    case PRISM_KIND_MOUSE: return razer_attr_read_matrix_brightness(d) * 100 / 255;
    case PRISM_KIND_MOUSE_MAT: return razer_mouse_mat_attr_read_set_brightness(d);
    case PRISM_KIND_ACCESSORY: return razer_accessory_attr_read_set_brightness(d);
    }
    return -1;
}

// MARK: - Software frames

extern _Thread_local int prism_write_only;

void prism_frame_matrix(void *p, int32_t rows, int32_t cols, const uint8_t *rgb, uint32_t row_mask) {
    Dev d = p;
    if (rows <= 0 || cols <= 0 || cols > 26) return;
    prism_write_only = 1;
    // One row per report: [row, start, stop, rgb...]. Unchanged rows are skipped.
    char buf[3 + 26 * 3];
    for (int r = 0; r < rows; r++) {
        if (!(row_mask & (1u << r))) continue;
        buf[0] = (char)r; buf[1] = 0; buf[2] = (char)(cols - 1);
        memcpy(buf + 3, rgb + (size_t)r * (size_t)cols * 3, (size_t)cols * 3);
        razer_attr_write_matrix_custom_frame(d, buf, 3 + cols * 3);
    }
    // "Custom frame" mode is also the draw command that shows the rows just written: send it every frame.
    razer_attr_write_mode_custom(d, "1", 1);
    prism_write_only = 0;
}

void prism_frame_single(void *p, int32_t kind, uint8_t r, uint8_t g, uint8_t b) {
    Dev d = p;
    const char buf[3] = { (char)r, (char)g, (char)b };
    switch (kind) {
    case PRISM_KIND_KEYBOARD: razer_attr_write_mode_static_no_store(d, buf, 3); break;
    case PRISM_KIND_MOUSE_DOCK: razer_mouse_dock_attr_write_mode_static_no_store(d, buf, 3); break;
    case PRISM_KIND_MOUSE_MAT: razer_mouse_mat_attr_write_mode_static_no_store(d, buf, 3); break;
    case PRISM_KIND_EGPU: razer_egpu_attr_write_mode_static_no_store(d, buf, 3); break;
    case PRISM_KIND_HEADPHONE: razer_headphone_attr_write_mode_static_no_store(d, buf, 3); break;
    case PRISM_KIND_ACCESSORY: razer_accessory_attr_write_mode_static(d, buf, 3); break; // no no-store variant
    }
}

void prism_frame_mouse(void *p, const uint8_t *rgb, int32_t zones) {
    Dev d = p;
    prism_write_only = 1;
    if (zones & PRISM_ZONE_LOGO) razer_attr_write_logo_mode_static_no_store(d, (const char *)rgb, 3);
    if (zones & PRISM_ZONE_SCROLL) razer_attr_write_scroll_mode_static_no_store(d, (const char *)rgb + 3, 3);
    if (zones & PRISM_ZONE_LEFT) razer_attr_write_left_mode_static_no_store(d, (const char *)rgb + 6, 3);
    if (zones & PRISM_ZONE_RIGHT) razer_attr_write_right_mode_static_no_store(d, (const char *)rgb + 9, 3);
    prism_write_only = 0;
}

// MARK: - Misc

int32_t prism_battery(void *p, int32_t kind) {
    char buf[16] = {0};
    if (kind == PRISM_KIND_KEYBOARD) razer_attr_read_mode_get_battery(p, buf);
    else if (kind == PRISM_KIND_MOUSE) razer_attr_read_get_battery(p, buf);
    else return -1;
    int v = atoi(buf);
    return v <= 0 ? -1 : v * 100 / 255;
}

int32_t prism_charging(void *p, int32_t kind) {
    char buf[16] = {0};
    if (kind == PRISM_KIND_KEYBOARD) razer_attr_read_mode_is_charging(p, buf);
    else if (kind == PRISM_KIND_MOUSE) razer_attr_read_is_charging(p, buf);
    else return -1;
    return atoi(buf) ? 1 : 0;
}

int32_t prism_get_dpi(void *p) { return razer_attr_read_dpi(p); }
void prism_set_dpi(void *p, int32_t dpi) { razer_attr_write_dpi(p, (ushort)dpi, (ushort)dpi); }
int32_t prism_get_poll(void *p) { return razer_attr_read_poll_rate(p); }
void prism_set_poll(void *p, int32_t hz) { razer_attr_write_poll_rate(p, (ushort)hz); }

// MARK: - Single-colour logo LED

void prism_logo_led(void *p, bool on) {
    struct razer_report r = razer_chroma_standard_set_led_state(VARSTORE, LOGO_LED, on ? ON : OFF);
    razer_mouse_transact((Dev)p, &r);
}

// MARK: - Wheel direction in mouse memory

/// One request/response, retried while the mouse is busy or asleep. Tries both transaction ids Razer mice use.
/// 1: done. 0: the device refused (not supported / failed). -1: no usable reply (asleep, busy, timed out).
static int obm(Dev d, uint8_t cls, uint8_t id, uint8_t size, const uint8_t *args, int nargs, struct razer_report *out) {
    const uint8_t txns[2] = { 0x1F, 0x3F };
    bool refused = false;
    for (int t = 0; t < 2; t++) {
        for (int attempt = 0; attempt < 3; attempt++) {
            struct razer_report r = get_razer_report(cls, id, size);
            r.transaction_id.id = txns[t];
            if (nargs) memcpy(r.arguments, args, (size_t)nargs);
            *out = razer_mouse_transact(d, &r);
            if (out->command_class != cls || out->command_id.id != id) { usleep(20000); continue; }
            if (out->status == RAZER_CMD_SUCCESSFUL) return 1;
            if (out->status == RAZER_CMD_NOT_SUPPORTED || out->status == RAZER_CMD_FAILURE) { refused = true; break; }
            usleep(50000); // busy, or a wireless mouse waking up
        }
    }
    return refused ? 0 : -1;
}

int32_t prism_poll_raise(void *p, int32_t *hz) {
    Dev d = p;
    struct razer_report o;
    int r = obm(d, 0x00, 0x85, 0x01, NULL, 0, &o);
    if (r != 1) return r;
    int cur = o.arguments[0] == 0x01 ? 1000 : o.arguments[0] == 0x02 ? 500 : o.arguments[0] == 0x08 ? 125 : 0;
    if (cur == 1000) { *hz = 1000; return 1; }
    // Below 1000 Hz (or a code this protocol doesn't name): an 8000 Hz-class device reports through the
    // extended command; leave those alone rather than risk lowering them.
    if (obm(d, 0x00, 0xC0, 0x02, NULL, 0, &o) == 1) { *hz = -1; return 1; }
    const uint8_t a = 0x01;
    r = obm(d, 0x00, 0x05, 0x01, &a, 1, &o);
    if (r != 1) { *hz = cur; return cur ? 1 : r; }
    *hz = 1000;
    return 1;
}

static uint8_t active_profile(Dev d) {
    struct razer_report o;
    if (obm(d, 0x05, 0x84, 0x01, NULL, 0, &o) == 1 && o.arguments[0] != 0) return o.arguments[0];
    return 1; // the built-in profile
}

/// fnId / code currently assigned to a wheel button. Same results as obm().
static int wheel_assignment(Dev d, uint8_t profile, uint8_t button, uint8_t *fn, uint8_t *code) {
    struct razer_report o;
    const uint8_t a[3] = { profile, button, 0x00 };
    int r = obm(d, 0x02, 0x8C, 0x50, a, 3, &o);
    if (r != 1) return r;
    if (o.arguments[1] != button) return -1;
    *fn = o.arguments[3];
    *code = o.arguments[5];
    return 1;
}

int32_t prism_wheel_fw_state(void *p) {
    Dev d = p;
    struct razer_report o;
    int r = obm(d, 0x02, 0x84, 0x50, NULL, 0, &o);
    if (r < 0) return PRISM_WHEEL_NO_ANSWER;
    if (r == 0) return PRISM_WHEEL_UNSUPPORTED;
    int count = o.arguments[0];
    bool up = false, down = false;
    for (int i = 1; i <= count && i < 80; i++) { up |= o.arguments[i] == 9; down |= o.arguments[i] == 10; }
    if (!up || !down) return PRISM_WHEEL_UNSUPPORTED;
    uint8_t prof = active_profile(d), f9, c9, f10, c10;
    int a9 = wheel_assignment(d, prof, 9, &f9, &c9);
    int a10 = a9 == 1 ? wheel_assignment(d, prof, 10, &f10, &c10) : a9;
    if (a9 < 0 || a10 < 0) return PRISM_WHEEL_NO_ANSWER;
    if (a9 == 0 || a10 == 0) return PRISM_WHEEL_UNSUPPORTED;
    if (f9 == 1 && f10 == 1 && c9 == 9 && c10 == 10) return PRISM_WHEEL_FACTORY;
    if (f9 == 1 && f10 == 1 && c9 == 10 && c10 == 9) return PRISM_WHEEL_REVERSED;
    return PRISM_WHEEL_CUSTOM;
}

int32_t prism_wheel_fw_set(void *p, bool reversed) {
    Dev d = p;
    const uint8_t profiles[2] = { active_profile(d), 0x00 }; // stored (survives power-off), live copy (instant)
    struct razer_report o;
    for (int i = 0; i < 2; i++) {
        for (uint8_t b = 9; b <= 10; b++) {
            uint8_t code = reversed ? (b == 9 ? 10 : 9) : b;
            // [profile, button, mode normal, fn "mouse button", size 1, code, 0...]
            const uint8_t a[10] = { profiles[i], b, 0x00, 0x01, 0x01, code, 0, 0, 0, 0 };
            if (obm(d, 0x02, 0x0C, 0x50, a, 10, &o) != 1) return -1;
        }
    }
    return prism_wheel_fw_state(p) == (reversed ? PRISM_WHEEL_REVERSED : PRISM_WHEEL_FACTORY) ? 0 : -1;
}

// MARK: - Scroll SPI (private; same symbols Scroll Reverser links against)

typedef struct __IOHIDEvent *PrismHIDEventRef;
extern PrismHIDEventRef CGEventCopyIOHIDEvent(CGEventRef);
extern double IOHIDEventGetFloatValue(PrismHIDEventRef, uint32_t);
extern void IOHIDEventSetFloatValue(PrismHIDEventRef, uint32_t, double);
extern uint64_t IOHIDEventGetSenderID(PrismHIDEventRef);

#define PRISM_HID_SCROLL_X ((6u << 16) | 0)
#define PRISM_HID_SCROLL_Y ((6u << 16) | 1)

uint64_t prism_scroll_sender(CGEventRef event) {
    PrismHIDEventRef e = CGEventCopyIOHIDEvent(event);
    if (!e) return 0;
    uint64_t s = IOHIDEventGetSenderID(e);
    CFRelease(e);
    return s;
}

void prism_scroll_scale_hid(CGEventRef event, double vmul, double hmul) {
    PrismHIDEventRef e = CGEventCopyIOHIDEvent(event);
    if (!e) return;
    if (vmul != 1) IOHIDEventSetFloatValue(e, PRISM_HID_SCROLL_Y, IOHIDEventGetFloatValue(e, PRISM_HID_SCROLL_Y) * vmul);
    if (hmul != 1) IOHIDEventSetFloatValue(e, PRISM_HID_SCROLL_X, IOHIDEventGetFloatValue(e, PRISM_HID_SCROLL_X) * hmul);
    CFRelease(e);
}
