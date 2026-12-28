import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let preferences = Preferences()
    private let renderer: Renderer
    private var windows: [String: WallpaperWindow] = [:]
    private lazy var lockScreen = LockScreen(preferences: preferences, renderer: renderer)
    private var locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private lazy var thumbnails = Thumbnails(renderer: renderer)
    private let pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "")

    init(renderer: Renderer) { self.renderer = renderer }

    func applicationDidFinishLaunching(_: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "Burrow"
        statusItem.button?.image = menuBarIcon()
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Next Scene", action: #selector(nextScene), keyEquivalent: "")
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit Burrow", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem.menu = menu

        preferences.onChange = { [weak self] in self?.apply() }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(apply), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(updatePlayback), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        let system = DistributedNotificationCenter.default()
        system.addObserver(self, selector: #selector(screenLocked), name: .init("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        system.addObserver(self, selector: #selector(screenUnlocked), name: .init("com.apple.screenIsUnlocked"), object: nil, suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(rebuild), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // No main menu in a menu bar app, so ⌘W needs handling here.
            guard let window = self?.settingsWindow, window.isKeyWindow, event.charactersIgnoringModifiers == "w",
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return event }
            window.performClose(nil)
            return nil
        }
        ScreenSaver.updateIfInstalled()
        apply()
    }

    /// Opening the app again while it runs shows Settings.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showSettings()
        return false
    }

    func menuNeedsUpdate(_: NSMenu) { pauseItem.title = preferences.settings.paused ? "Resume" : "Pause" }

    @objc private func apply() {
        let screens = Dictionary(NSScreen.screens.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, window) in windows where screens[id] == nil {
            window.close()
            windows[id] = nil
        }
        for (id, screen) in screens {
            let window = windows[id] ?? WallpaperWindow()
            windows[id] = window
            window.show(preferences.settings[id], placement: preferences.settings.placements[id] ?? .fill, on: screen,
                        framesPerSecond: preferences.settings.framesPerSecond, renderer: renderer)
        }
        updatePlayback()
        lockScreen.update()
    }

    /// macOS keeps a wallpaper for each Space.
    @objc private func spaceChanged() { lockScreen.update() }

    /// Windows made or kept while a display was asleep may not draw after it wakes, so start over with new ones.
    @objc private func rebuild() {
        let old = windows
        windows = [:]
        apply()
        for (id, window) in old {
            windows[id]?.seconds = window.seconds
            window.close()
        }
    }

    @objc private func updatePlayback() {
        for window in windows.values { window.update(allowed: !locked && !preferences.settings.paused) }
    }

    @objc private func screenLocked() { locked = true; updatePlayback() }
    @objc private func screenUnlocked() { locked = false; rebuild() }
    @objc private func nextScene() { preferences.settings.advance(displays: Array(windows.keys)) }
    @objc private func togglePause() { preferences.settings.paused.toggle() }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(preferences: preferences, renderer: renderer, thumbnails: thumbnails)))
            window.title = "Burrow Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 720, height: 600))
            window.center()
            window.setFrameAutosaveName("Settings")
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Nothing in Settings needs to keep running once it's closed.
    func windowWillClose(_: Notification) {
        settingsWindow?.contentViewController = nil
        settingsWindow = nil
    }
}

// Two copies would stack wallpapers. The lock is held until the process ends.
let instanceLock = open(NSTemporaryDirectory() + "local.burrow.lock", O_CREAT | O_RDWR | O_CLOEXEC | O_EXLOCK | O_NONBLOCK, 0o600)
if instanceLock < 0, errno == EWOULDBLOCK { exit(0) }

let app = NSApplication.shared
let delegate: AppDelegate
do { delegate = AppDelegate(renderer: try Renderer()) } catch { fatalError("Burrow can't use the GPU: \(error)") }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
