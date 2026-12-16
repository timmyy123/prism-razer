import SwiftUI
import AppKit

@main
struct PrismApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            Button("Open Prism") { MainWindow.show() }
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
        } label: {
            Image(nsImage: PrismMark.menuBar)
        }
        .menuBarExtraStyle(.menu)
        .commands {
            // App menu while Prism is in the Dock.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { SettingsWindow.show() }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.start()
            if CommandLine.arguments.contains("--open") || CommandLine.arguments.contains("--studio") { MainWindow.show() }
            if CommandLine.arguments.contains("--settings") { SettingsWindow.show() }
            if CommandLine.arguments.contains("--gallery") { AppState.shared.studioRoute = .gallery; MainWindow.show() }
            // --device "Name": open the window on that device's page.
            if let i = CommandLine.arguments.firstIndex(of: "--device"), i + 1 < CommandLine.arguments.count {
                let name = CommandLine.arguments[i + 1]
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if let d = AppState.shared.devices.first(where: { $0.spec.name.localizedCaseInsensitiveContains(name) }) {
                        AppState.shared.studioRoute = .device(d.location)
                        MainWindow.show()
                    }
                }
            }
            // --effect "Name": open the window on that Studio effect.
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--effect"), i + 1 < args.count,
               let e = AppState.shared.config.effects.first(where: { $0.name == args[i + 1] }) {
                AppState.shared.studioRoute = .effect(e.id)
                MainWindow.show()
            }
        }
    }

    /// Opening Prism.app again (Finder, Spotlight, `open`) shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { MainWindow.show() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppState.shared.flush() }
    }
}

/// A window created when shown and destroyed when closed, so its views cost nothing while it isn't open.
/// While any of these windows is open Prism shows in the Dock; with none open it's menu-bar only.
@MainActor
final class OnDemandWindow {
    private static var openCount = 0
    private static func updateDock() {
        NSApp.setActivationPolicy(openCount > 0 ? .regular : .accessory)
    }

    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private let make: () -> NSWindow

    init(_ make: @escaping () -> NSWindow) { self.make = make }

    func show() {
        if window == nil {
            let w = make()
            w.isReleasedWhenClosed = false
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let o = self.closeObserver { NotificationCenter.default.removeObserver(o) }
                    self.closeObserver = nil
                    OnDemandWindow.openCount -= 1
                    OnDemandWindow.updateDock()
                    // Drop the hosting controller on the next turn so SwiftUI can finish tearing down.
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.window?.contentViewController = nil; self.window = nil } }
                    // Give freed window/SwiftUI pages back to the OS once teardown has settled.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { malloc_zone_pressure_relief(nil, 0) }
                }
            }
            window = w
            OnDemandWindow.openCount += 1
            OnDemandWindow.updateDock()
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // Don't start with a text field focused: stray typing would rename an effect.
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { _ = self?.window?.makeFirstResponder(nil) } }
    }
}

@MainActor
enum MainWindow {
    private static let window = OnDemandWindow {
        let host = NSHostingController(rootView: MainView().environment(AppState.shared))
        host.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentViewController: host)
        w.title = String(localized: "Prism")
        w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        w.toolbarStyle = .unified
        w.collectionBehavior.insert(.fullScreenPrimary) // green button = full screen
        w.setContentSize(NSSize(width: 1100, height: 760))
        w.contentMinSize = NSSize(width: 900, height: 620)
        w.setFrameAutosaveName("PrismStudio")
        if !w.setFrameUsingName("PrismStudio") { w.center() }
        return w
    }

    static func show() { window.show() }

    /// Opens the window on one device's page.
    static func show(device location: UInt32) {
        AppState.shared.studioRoute = .device(location)
        window.show()
    }
}

@MainActor
enum SettingsWindow {
    private static let window = OnDemandWindow {
        let host = NSHostingController(rootView: SettingsView().environment(AppState.shared))
        host.sizingOptions = [.preferredContentSize]
        let w = NSWindow(contentViewController: host)
        w.title = String(localized: "Settings")
        w.styleMask = [.titled, .closable, .fullSizeContentView]
        w.toolbarStyle = .preference
        w.center()
        return w
    }

    static func show() { window.show() }
}
