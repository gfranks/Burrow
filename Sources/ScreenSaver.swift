import AppKit

/// Installs the screen saver that ships inside the app. macOS has no public way to select one, so that's left to System Settings.
enum ScreenSaver {
    private static let source = Bundle.main.url(forResource: "Burrow", withExtension: "saver")
    private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Screen Savers")
    private static let installed = folder.appendingPathComponent("Burrow.saver")

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: installed.path) }

    static func install() throws {
        guard let source else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try remove()
        try FileManager.default.copyItem(at: source, to: installed)
    }

    static func remove() throws {
        if isInstalled { try FileManager.default.removeItem(at: installed) }
    }

    static func updateIfInstalled() {
        func version(_ url: URL?) -> String? {
            url.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }?["CFBundleVersion"] as? String
        }
        if isInstalled, version(source) != version(installed) { try? install() }
    }

    static func openSystemSettings() {
        // Newer macOS versions have no screen saver page of its own. It's a button on the Wallpaper page.
        let hasOwnPage = FileManager.default.fileExists(atPath: "/System/Library/ExtensionKit/Extensions/ScreenSaver.appex")
        let page = hasOwnPage ? "ScreenSaver" : "Wallpaper"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.\(page)-Settings.extension")!)
    }
}
