import AppKit

/// Sits above the macOS wallpaper and below the desktop icons.
final class WallpaperWindow: NSWindow {
    private var shown: Wallpaper?
    private var wallpaperView: WallpaperView? { contentView as? WallpaperView }
    var isPlaying: Bool { wallpaperView?.playing ?? false }
    /// How far along the scene is, so a replacement window can carry on from there.
    var seconds: Double {
        get { (contentView as? SceneView)?.seconds ?? 0 }
        set { (contentView as? SceneView)?.seconds = newValue }
    }

    init() {
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hasShadow = false
        // The usual zoom on opening would leave a gap around the edges, for good if the display is asleep.
        animationBehavior = .none
        // Until the first frame is drawn, the normal wallpaper shows through.
        isOpaque = false
        backgroundColor = .clear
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
        let visible = occlusionState.contains(.visible)
        wallpaperView?.playing = allowed && visible
        // Paused scenes still need a picture, at the right size.
        if visible, !allowed { (contentView as? SceneView)?.draw() }
    }

    override func close() {
        wallpaperView?.playing = false
        super.close()
    }
}
