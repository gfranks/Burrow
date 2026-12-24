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

    var title: String {
        switch self {
        case .scene(let scene): scene.title
        case .video(let path): (path as NSString).lastPathComponent
        }
    }
    var next: Wallpaper {
        switch self {
        case .scene(let scene): .scene(scene.next)
        case .video: .scene(Scene.allCases[0])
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

    subscript(display: String) -> Wallpaper {
        get { perDisplay ? displays[display] ?? wallpaper : wallpaper }
        set { if perDisplay { displays[display] = newValue } else { wallpaper = newValue } }
    }

    mutating func advance(displays ids: [String]) {
        guard perDisplay else { return wallpaper = wallpaper.next }
        for id in ids { self[id] = self[id].next }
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
