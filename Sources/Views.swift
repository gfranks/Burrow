import AVFoundation
import MetalKit

protocol WallpaperView: NSView {
    var playing: Bool { get set }
}

func makeWallpaperView(_ wallpaper: Wallpaper, renderer: Renderer) -> WallpaperView {
    switch wallpaper {
    case .scene(let scene): return SceneView(scene: scene, renderer: renderer)
    // A deleted file or an unplugged drive falls back to a scene.
    case .video(let path), .image(let path):
        guard FileManager.default.isReadableFile(atPath: path) else { return SceneView(scene: .gradient, renderer: renderer) }
        return wallpaper.isImage ? ImageView(path: path) : VideoView(url: URL(fileURLWithPath: path))
    }
}

final class SceneView: MTKView, MTKViewDelegate, WallpaperView {
    private let scene: Scene
    private let renderer: Renderer
    var seconds = 0.0
    private(set) var frames = 0
    private var lastDraw: CFTimeInterval?

    init(scene: Scene, renderer: Renderer) {
        self.scene = scene
        self.renderer = renderer
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = Renderer.pixelFormat
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isPaused = true
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    var playing: Bool {
        get { !isPaused }
        set {
            guard newValue == isPaused else { return }
            // Time stands still while paused, so the scene picks up where it stopped.
            lastDraw = nil
            isPaused = !newValue
        }
    }

    func mtkView(_: MTKView, drawableSizeWillChange _: CGSize) {}

    func draw(in _: MTKView) {
        let now = CACurrentMediaTime()
        if let lastDraw { seconds += now - lastDraw }
        lastDraw = now
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buffer = renderer.queue.makeCommandBuffer() else { return }
        renderer.encode(scene, seconds: seconds, size: drawableSize, pass: pass, into: buffer)
        buffer.present(drawable)
        buffer.commit()
        frames += 1
    }
}

/// Reads a picture the right way up, no larger than asked, and without transparency.
func loadImage(_ path: String, longestSide: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: longestSide] as CFDictionary) else { return nil }
    if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return image }
    guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context.makeImage()
}

final class ImageView: NSView, WallpaperView {
    /// Enough for a 6K display, without keeping a huge photo in memory.
    static let longestSide = 6144
    var playing = false

    init(path: String) {
        super.init(frame: .zero)
        let picture = CALayer()
        picture.contentsGravity = .resizeAspectFill
        picture.masksToBounds = true
        layer = picture
        wantsLayer = true
        DispatchQueue.global(qos: .userInitiated).async {
            let image = loadImage(path, longestSide: Self.longestSide)
            DispatchQueue.main.async { picture.contents = image }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

final class VideoView: NSView, WallpaperView {
    let player = AVQueuePlayer()
    private let looper: AVPlayerLooper

    init(url: URL) {
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        super.init(frame: .zero)
        player.isMuted = true
        // Otherwise the display would never go to sleep.
        player.preventsDisplaySleepDuringVideoPlayback = false
        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        layer = playerLayer
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var playing = false {
        didSet { if playing { player.play() } else { player.pause() } }
    }
}
