import AppKit

/// Sits above the macOS wallpaper and below the desktop icons.
final class WallpaperWindow: NSWindow {
    private var shown: Wallpaper?
    private var wallpaperView: WallpaperView? { contentView as? WallpaperView }
    var isPlaying: Bool { wallpaperView?.playing ?? false }

    init() {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hasShadow = false
        // The usual zoom on opening would leave a gap around the edges, for good if the display is asleep.
        animationBehavior = .none
        backgroundColor = .black
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // macOS would otherwise keep the window clear of the menu bar.
    override func constrainFrameRect(_ frame: NSRect, to _: NSScreen?) -> NSRect { frame }

    func show(_ wallpaper: Wallpaper, on screen: NSScreen, framesPerSecond: Int, renderer: Renderer) {
        if wallpaper != shown {
            shown = wallpaper
            wallpaperView?.playing = false
            contentView = switch wallpaper {
            case .scene(let scene): SceneView(scene: scene, renderer: renderer)
            // A deleted video or an unplugged drive falls back to a scene.
            case .video(let path): FileManager.default.isReadableFile(atPath: path)
                ? VideoView(url: URL(fileURLWithPath: path)) : SceneView(scene: .gradient, renderer: renderer)
            }
        }
        (contentView as? SceneView)?.preferredFramesPerSecond = framesPerSecond
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        orderFront(nil)
    }

    func update(allowed: Bool) {
        wallpaperView?.playing = allowed && occlusionState.contains(.visible)
    }

    override func close() {
        wallpaperView?.playing = false
        super.close()
    }
}
