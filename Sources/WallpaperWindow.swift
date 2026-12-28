import AppKit

/// Sits above the macOS wallpaper and below the desktop icons.
final class WallpaperWindow: NSWindow {
    private var shown: Wallpaper?
    private var placement = Placement.fill
    private var allowed = false
    private var watch: DispatchSourceFileSystemObject?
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

    func show(_ wallpaper: Wallpaper, placement: Placement = .fill, on screen: NSScreen, framesPerSecond: Int, renderer: Renderer) {
        self.placement = placement
        if wallpaper != shown {
            shown = wallpaper
            load(wallpaper, framesPerSecond: framesPerSecond, renderer: renderer)
        }
        (contentView as? SceneView)?.preferredFramesPerSecond = framesPerSecond
        (contentView as? PictureView)?.placement = placement
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        orderFront(nil)
    }

    private func load(_ wallpaper: Wallpaper, framesPerSecond: Int, renderer: Renderer) {
        wallpaperView?.playing = false
        contentView = makeWallpaperView(wallpaper, placement: placement, renderer: renderer)
        (contentView as? SceneView)?.preferredFramesPerSecond = framesPerSecond
        watch?.cancel()
        watch = nil
        // Loads again if the file is deleted, moved or replaced, which falls back to a scene if it's gone.
        guard let path = wallpaper.file?.path, case let file = open(path, O_EVTONLY | O_CLOEXEC), file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.delete, .rename], queue: .main)
        source.setCancelHandler { Darwin.close(file) }
        source.setEventHandler { [weak self] in
            self?.watch?.cancel()
            // Leaves time for a replacement to land under the same name.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let self, self.shown == wallpaper, self.watch === source else { return }
                self.load(wallpaper, framesPerSecond: framesPerSecond, renderer: renderer)
                self.update(allowed: self.allowed)
            }
        }
        watch = source
        source.resume()
    }

    func update(allowed: Bool) {
        self.allowed = allowed
        let visible = occlusionState.contains(.visible)
        wallpaperView?.playing = allowed && visible
        // Paused scenes still need a picture, at the right size.
        if visible, !allowed { (contentView as? SceneView)?.draw() }
    }

    override func close() {
        watch?.cancel()
        watch = nil
        wallpaperView?.playing = false
        super.close()
    }
}
