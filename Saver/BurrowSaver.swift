import AppKit
import ScreenSaver

/// Plays whatever is picked in the Burrow app.
@objc(BurrowSaverView)
final class BurrowSaverView: ScreenSaverView {
    private var wallpaper: WallpaperView?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        // macOS often leaves a finished screen saver running without calling stopAnimation.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(tearDown), name: .init("com.apple.screensaver.willstop"),
                                                            object: nil, suspensionBehavior: .deliverImmediately)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func startAnimation() {
        super.startAnimation()
        guard wallpaper == nil, let renderer = try? Renderer() else { return }
        // The home folder macOS reports here is the screen saver host's own container.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let settings = Settings(preferencesFile: URL(fileURLWithPath: home + "/Library/Preferences/local.burrow.plist"))
        let display = (window?.screen ?? NSScreen.main)?.uuid ?? ""
        let view = makeWallpaperView(settings[display], placement: settings.placements[display] ?? .fill, renderer: renderer)
        (view as? SceneView)?.preferredFramesPerSecond = settings.framesPerSecond
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        view.playing = true
        wallpaper = view
    }

    override func stopAnimation() {
        super.stopAnimation()
        tearDown()
    }

    @objc private func tearDown() {
        wallpaper?.playing = false
        wallpaper?.removeFromSuperview()
        wallpaper = nil
    }
}
