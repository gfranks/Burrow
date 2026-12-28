import AppKit
import ServiceManagement
import SwiftUI

struct DisplayInfo: Identifiable, Equatable {
    let id: String, name: String
    static var connected: [DisplayInfo] { NSScreen.screens.map { DisplayInfo(id: $0.uuid, name: $0.localizedName) } }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let renderer: Renderer
    let thumbnails: Thumbnails
    @State private var displays = DisplayInfo.connected

    var body: some View {
        TabView {
            LibraryView(preferences: preferences, renderer: renderer, thumbnails: thumbnails, displays: displays).tabItem { Text("Wallpapers") }
            GeneralView(preferences: preferences, displays: displays).tabItem { Text("General") }
        }
        .padding(.top, 8)
        .frame(minWidth: 560, idealWidth: 720, minHeight: 440, idealHeight: 600)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in displays = DisplayInfo.connected }
    }
}

struct GeneralView: View {
    @ObservedObject var preferences: Preferences
    let displays: [DisplayInfo]
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var screenSaver = ScreenSaver.isInstalled
    @State private var screenSaverError: String?

    var body: some View {
        Form {
            Section {
                ForEach(displays) { display in
                    Picker(display.name, selection: Binding(get: { preferences.settings.placements[display.id] ?? .fill },
                                                            set: { preferences.settings.placements[display.id] = $0 })) {
                        ForEach(Placement.allCases) { Text($0.title).tag($0) }
                    }
                }
            } header: { Text("Videos and pictures") } footer: {
                Text("Fill covers the whole display and cuts off what doesn't fit. Fit shows the whole picture, with a blurred copy of it around the edges.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Use as screen saver", isOn: Binding(get: { screenSaver }, set: setScreenSaver))
                if screenSaver {
                    LabeledContent("Then pick Burrow once in System Settings") { Button("Open…") { ScreenSaver.openSystemSettings() } }
                }
                if let screenSaverError { Text(screenSaverError).foregroundStyle(.red) }
                Toggle("Match the lock screen", isOn: $preferences.settings.matchLockScreen)
            } header: { Text("When you're away") } footer: {
                Text("Matching the lock screen replaces your macOS wallpaper with a still picture. If you use one of Apple's moving wallpapers, you'll need to pick it again after turning this off.").foregroundStyle(.secondary)
            }
            Section {
                Picker("Scene frame rate", selection: $preferences.settings.framesPerSecond) {
                    ForEach([15, 30, 60], id: \.self) { Text("\($0) per second").tag($0) }
                }
                Toggle("Pause", isOn: $preferences.settings.paused)
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                if let loginError { Text(loginError).foregroundStyle(.red) }
            } header: { Text("General") } footer: {
                Text("Burrow also pauses by itself on any display that is covered, asleep or locked.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func setScreenSaver(_ on: Bool) {
        do {
            if on { try ScreenSaver.install() } else { try ScreenSaver.remove() }
            screenSaverError = nil
        } catch { screenSaverError = error.localizedDescription }
        screenSaver = ScreenSaver.isInstalled
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
