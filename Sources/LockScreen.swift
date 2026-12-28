import AVFoundation
import AppKit
import CryptoKit
import MetalKit

/// Keeps the macOS wallpaper, which the lock screen shows, set to a still of Burrow's.
final class LockScreen {
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Burrow/Lock Screen")
    /// What macOS reports for its own moving wallpapers.
    private static let standard = URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic")
    private static let originalsKey = "originalWallpapers"

    private let preferences: Preferences
    private let renderer: Renderer
    private var generation = 0

    init(preferences: Preferences, renderer: Renderer) {
        self.preferences = preferences
        self.renderer = renderer
    }

    func update() {
        generation += 1
        let current = generation, renderer = renderer
        for screen in NSScreen.screens {
            guard preferences.settings.matchLockScreen else { restore(screen); continue }
            let wallpaper = preferences.settings[screen.uuid], placement = preferences.settings.placements[screen.uuid] ?? .fill
            let size = CGSize(width: screen.frame.width * screen.backingScaleFactor, height: screen.frame.height * screen.backingScaleFactor)
            let file = Self.file(for: wallpaper, placement: placement, size: size)
            if Self.isOurs(screen), NSWorkspace.shared.desktopImageURL(for: screen)?.lastPathComponent == file.lastPathComponent { continue }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                guard FileManager.default.fileExists(atPath: file.path) || Self.write(Self.still(of: wallpaper, placement: placement, size: size, renderer: renderer), to: file) else { return }
                DispatchQueue.main.async {
                    guard let self, self.generation == current else { return }
                    self.set(file, on: screen)
                }
            }
        }
    }

    private func set(_ file: URL, on screen: NSScreen) {
        if !Self.isOurs(screen), let original = NSWorkspace.shared.desktopImageURL(for: screen) {
            var originals = UserDefaults.standard.dictionary(forKey: Self.originalsKey) ?? [:]
            originals[screen.uuid] = original.path
            UserDefaults.standard.set(originals, forKey: Self.originalsKey)
        }
        Self.apply(file, to: screen)
    }

    /// Also runs when changing Space while off, so every Space gets its old wallpaper back once it's visited.
    private func restore(_ screen: NSScreen) {
        guard Self.isOurs(screen) else { return }
        let path = UserDefaults.standard.dictionary(forKey: Self.originalsKey)?[screen.uuid] as? String
        let original = path.map { URL(fileURLWithPath: $0) }
        Self.apply(original.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? Self.standard, to: screen)
    }

    private static func apply(_ file: URL, to screen: NSScreen) {
        do {
            try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true])
        } catch { NSLog("Burrow couldn't set the macOS wallpaper: %@", error.localizedDescription) }
    }

    private static func isOurs(_ screen: NSScreen) -> Bool {
        NSWorkspace.shared.desktopImageURL(for: screen)?.deletingLastPathComponent().path == folder.path
    }

    /// Each picture has its own name, because macOS ignores a changed file with the same one.
    static func file(for wallpaper: Wallpaper, placement: Placement = .fill, size: CGSize) -> URL {
        var key = "\(wallpaper)|\(Int(size.width))x\(Int(size.height))"
        if wallpaper.file != nil, placement != .fill { key += "|\(placement)" }
        if let path = wallpaper.file?.path, let made = try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date {
            key += "|\(made.timeIntervalSince1970)"
        }
        let name = SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".jpg")
    }

    private static func write(_ image: CGImage?, to file: URL) -> Bool {
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return true
        } catch { return false }
    }

    static func still(of wallpaper: Wallpaper, placement: Placement = .fill, size: CGSize, renderer: Renderer) -> CGImage? {
        let picture = still(of: wallpaper, size: size, renderer: renderer)
        // macOS fills the display with the middle of the picture by itself.
        guard placement != .fill, let picture, let file = wallpaper.file, FileManager.default.isReadableFile(atPath: file.path),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return picture }
        context.interpolationQuality = .high
        let bounds = CGRect(origin: .zero, size: size)
        func draw(_ image: CGImage, _ placement: Placement) {
            context.draw(image, in: placement.frame(for: CGSize(width: image.width, height: image.height), in: bounds))
        }
        if placement == .fit, let backdrop = makeBackdrop(of: wallpaper) { draw(backdrop, .fill) }
        draw(picture, placement)
        return context.makeImage()
    }

    private static func still(of wallpaper: Wallpaper, size: CGSize, renderer: Renderer) -> CGImage? {
        switch wallpaper {
        case .scene(let scene): return renderer.image(of: scene, seconds: 20, size: size)
        case .image(let path):
            return loadImage(path, longestSide: ImageView.longestSide) ?? renderer.image(of: .gradient, seconds: 20, size: size)
        case .video(let path):
            guard FileManager.default.isReadableFile(atPath: path) else { return renderer.image(of: .gradient, seconds: 20, size: size) }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
            generator.appliesPreferredTrackTransform = true
            // The first frame, since that's also where the video starts after unlocking.
            return try? generator.copyCGImage(at: .zero, actualTime: nil)
        }
    }
}
