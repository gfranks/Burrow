import AppKit

enum Scene: String, CaseIterable, Codable, Identifiable {
    case gradient, stars, waves
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gradient: "Gradient"
        case .stars: "Starfield"
        case .waves: "Waves"
        }
    }
    var next: Scene { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
}

enum Wallpaper: Codable, Hashable {
    case scene(Scene)
    case video(String)
    case image(String)

    var title: String {
        switch self {
        case .scene(let scene): scene.title
        case .video(let path), .image(let path): ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        }
    }
    var file: URL? {
        switch self {
        case .scene: nil
        case .video(let path), .image(let path): URL(fileURLWithPath: path)
        }
    }
    var isImage: Bool { if case .image = self { true } else { false } }
    var next: Wallpaper {
        switch self {
        case .scene(let scene): .scene(scene.next)
        case .video, .image: .scene(Scene.allCases[0])
        }
    }
}

struct Settings: Codable, Equatable {
    var wallpaper = Wallpaper.scene(.gradient)
    var perDisplay = false
    /// Keyed by display UUID. Displays without an entry use `wallpaper`.
    var displays: [String: Wallpaper] = [:]
    var framesPerSecond = 30
    var paused = false
    var matchLockScreen = false
    /// Where the library is, if not in the usual place.
    var folder: String?

    subscript(display: String) -> Wallpaper {
        get { perDisplay ? displays[display] ?? wallpaper : wallpaper }
        set { if perDisplay { displays[display] = newValue } else { wallpaper = newValue } }
    }

    mutating func advance(displays ids: [String]) {
        guard perDisplay else { return wallpaper = wallpaper.next }
        for id in ids { self[id] = self[id].next }
    }

    /// Replaces a wallpaper that's gone.
    mutating func forget(_ gone: Wallpaper) {
        if wallpaper == gone { wallpaper = .scene(.gradient) }
        displays = displays.mapValues { $0 == gone ? .scene(.gradient) : $0 }
    }
}

extension Settings {
    /// Settings saved by an older version lack the newer keys, which then keep their defaults.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        wallpaper = try saved.decodeIfPresent(Wallpaper.self, forKey: .wallpaper) ?? wallpaper
        perDisplay = try saved.decodeIfPresent(Bool.self, forKey: .perDisplay) ?? perDisplay
        displays = try saved.decodeIfPresent([String: Wallpaper].self, forKey: .displays) ?? displays
        framesPerSecond = try saved.decodeIfPresent(Int.self, forKey: .framesPerSecond) ?? framesPerSecond
        paused = try saved.decodeIfPresent(Bool.self, forKey: .paused) ?? paused
        matchLockScreen = try saved.decodeIfPresent(Bool.self, forKey: .matchLockScreen) ?? matchLockScreen
        folder = try saved.decodeIfPresent(String.self, forKey: .folder)
    }

    /// Reads the app's settings from another process, where UserDefaults would look in the wrong place.
    init(preferencesFile: URL) {
        let data = NSDictionary(contentsOf: preferencesFile)?["settings"] as? Data
        self = data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
}

final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    var onChange: (() -> Void)?
    @Published var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(settings), forKey: "settings")
            onChange?()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: "settings").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }
}

extension NSScreen {
    /// Stays the same across restarts and reconnects, unlike the display number.
    var uuid: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return String(number) }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
