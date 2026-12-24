import AVFoundation
import AppKit
import UniformTypeIdentifiers

/// The folder of videos and pictures. Whatever is in it is the library, so there's no separate list to keep in step.
enum Library {
    static let standardFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/Burrow")
    static let videos: [UTType] = [.mpeg4Movie, .quickTimeMovie, .appleProtectedMPEG4Video]
    static let pictures: [UTType] = [.jpeg, .png, .heic, .heif, .tiff, .webP, .bmp] + [UTType("public.avif")].compactMap { $0 }

    struct Item: Hashable, Identifiable {
        let wallpaper: Wallpaper
        /// Changes when the file does, for example while it's still being copied in.
        var version = ""
        var id: Wallpaper { wallpaper }
    }

    struct Failure: LocalizedError { let errorDescription: String? }

    static func wallpaper(for file: URL) -> Wallpaper? {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return nil }
        if videos.contains(where: type.conforms) { return .video(file.path) }
        if pictures.contains(where: type.conforms) { return .image(file.path) }
        return nil
    }

    static func item(_ file: URL) -> Item? {
        guard let wallpaper = wallpaper(for: file), let about = try? FileManager.default.attributesOfItem(atPath: file.resolvingSymlinksInPath().path),
              about[.type] as? FileAttributeType == .typeRegular else { return nil }
        let modified = (about[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return Item(wallpaper: wallpaper, version: "\(modified) \(about[.size] ?? 0)")
    }

    static func items(in folder: URL) -> [Item] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.compactMap { item(folder.appendingPathComponent($0)) }
            .sorted { $0.wallpaper.title.localizedStandardCompare($1.wallpaper.title) == .orderedAscending }
    }

    /// Copies a file into the folder without ever replacing one that's there.
    static func add(_ file: URL, to folder: URL) throws -> Wallpaper {
        guard item(file) != nil else { throw Failure(errorDescription: "Burrow can't show “\(file.lastPathComponent)”.") }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if file.deletingLastPathComponent().resolvingSymlinksInPath() == folder.resolvingSymlinksInPath() {
            return wallpaper(for: folder.appendingPathComponent(file.lastPathComponent))!
        }
        // A hidden name keeps a half-copied file out of the library.
        let partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        defer { try? files.removeItem(at: partial) }
        try files.copyItem(at: file.resolvingSymlinksInPath(), to: partial)
        let name = file.deletingPathExtension().lastPathComponent
        var number = 1, target = folder.appendingPathComponent(file.lastPathComponent)
        while files.fileExists(atPath: target.path) {
            number += 1
            target = folder.appendingPathComponent("\(name) \(number).\(file.pathExtension)")
        }
        try files.moveItem(at: partial, to: target)
        return wallpaper(for: target)!
    }
}

/// Makes the grid's pictures one at a time and remembers them.
actor Thumbnails {
    static let size = CGSize(width: 480, height: 270)
    private let renderer: Renderer
    private var made: [Library.Item: CGImage] = [:]

    init(renderer: Renderer) { self.renderer = renderer }

    func image(for item: Library.Item) -> CGImage? {
        if let image = made[item] { return image }
        guard let image = make(item.wallpaper) else { return nil }
        made = made.filter { $0.key.wallpaper != item.wallpaper }
        made[item] = image
        return image
    }

    private func make(_ wallpaper: Wallpaper) -> CGImage? {
        switch wallpaper {
        case .scene(let scene): return renderer.image(of: scene, seconds: 20, size: Self.size)
        case .image(let path): return loadImage(path, longestSide: Int(Self.size.width * 1.5))
        case .video(let path):
            let asset = AVURLAsset(url: URL(fileURLWithPath: path)), generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: Self.size.width * 1.5, height: 0)
            // A second in, since many videos fade in from black.
            return (try? generator.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil)) ?? (try? generator.copyCGImage(at: .zero, actualTime: nil))
        }
    }
}

extension Settings {
    var libraryFolder: URL { folder.map { URL(fileURLWithPath: $0) } ?? Library.standardFolder }
}
