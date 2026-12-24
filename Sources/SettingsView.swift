import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct DisplayInfo: Identifiable, Equatable {
    let id: String, name: String
    static var connected: [DisplayInfo] { NSScreen.screens.map { DisplayInfo(id: $0.uuid, name: $0.localizedName) } }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @State private var displays = DisplayInfo.connected
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Wallpaper") {
                if preferences.settings.perDisplay {
                    ForEach(displays) { row($0.name, $preferences.settings[$0.id]) }
                } else {
                    row("All displays", $preferences.settings.wallpaper)
                }
                Toggle("Different wallpaper on each display", isOn: $preferences.settings.perDisplay)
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
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in displays = DisplayInfo.connected }
    }

    private func row(_ name: String, _ wallpaper: Binding<Wallpaper>) -> some View {
        HStack {
            Picker(name, selection: wallpaper) {
                ForEach(Scene.allCases) { Text($0.title).tag(Wallpaper.scene($0)) }
                if case .video = wallpaper.wrappedValue { Text(wallpaper.wrappedValue.title).tag(wallpaper.wrappedValue) }
            }
            Button("Choose Video…") { chooseVideo(wallpaper) }
        }
    }

    private func chooseVideo(_ wallpaper: Binding<Wallpaper>) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .appleProtectedMPEG4Video]
        panel.begin { if $0 == .OK, let url = panel.url { wallpaper.wrappedValue = .video(url.path) } }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
