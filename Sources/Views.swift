import AVFoundation
import CoreImage.CIFilterBuiltins
import MetalKit

protocol WallpaperView: NSView {
    var playing: Bool { get set }
}

func makeWallpaperView(_ wallpaper: Wallpaper, placement: Placement = .fill, renderer: Renderer) -> WallpaperView {
    switch wallpaper {
    case .scene(let scene): return SceneView(scene: scene, renderer: renderer)
    // A deleted file or an unplugged drive falls back to a scene.
    case .video(let path), .image(let path):
        guard FileManager.default.isReadableFile(atPath: path) else { return SceneView(scene: .gradient, renderer: renderer) }
        let view = wallpaper.isImage ? ImageView(path: path) : VideoView(path: path)
        view.placement = placement
        return view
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

/// A small still of a video or picture.
func smallPicture(of wallpaper: Wallpaper, width: Int) -> CGImage? {
    switch wallpaper {
    case .scene: return nil
    case .image(let path): return loadImage(path, longestSide: width)
    case .video(let path):
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: width, height: 0)
        // A second in, since many videos fade in from black.
        return (try? generator.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil)) ?? (try? generator.copyCGImage(at: .zero, actualTime: nil))
    }
}

/// A blurred, darkened still that goes behind a picture that doesn't fill the display.
func makeBackdrop(of wallpaper: Wallpaper) -> CGImage? {
    guard let small = smallPicture(of: wallpaper, width: 480) else { return nil }
    let picture = CIImage(cgImage: small), blur = CIFilter.gaussianBlur(), dim = CIFilter.exposureAdjust()
    blur.inputImage = picture.clampedToExtent()
    blur.radius = 16
    dim.inputImage = blur.outputImage
    dim.ev = -1.3
    return dim.outputImage.flatMap { CIContext().createCGImage($0, from: picture.extent) }
}

/// Places a video or picture on the display, over a blurred copy if it doesn't fill it.
class PictureView: NSView, WallpaperView {
    let picture: CALayer
    let backdrop = CALayer()
    private let wallpaper: Wallpaper
    private var backdropRequested = false
    var playing = false
    var placement = Placement.fill { didSet { if placement != oldValue { place() } } }
    /// Unknown until the file has been read.
    var pictureSize: CGSize? { didSet { place() } }

    init(_ wallpaper: Wallpaper, picture: CALayer) {
        self.wallpaper = wallpaper
        self.picture = picture
        super.init(frame: .zero)
        let root = CALayer()
        root.masksToBounds = true
        backdrop.contentsGravity = .resizeAspectFill
        backdrop.masksToBounds = true
        root.addSublayer(backdrop)
        root.addSublayer(picture)
        layer = root
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        backdrop.isHidden = placement != .fit
        picture.isHidden = pictureSize == nil
        picture.frame = placement.frame(for: pictureSize ?? bounds.size, in: bounds)
        CATransaction.commit()
        guard placement == .fit, !backdropRequested else { return }
        backdropRequested = true
        DispatchQueue.global(qos: .userInitiated).async { [wallpaper, backdrop] in
            let image = makeBackdrop(of: wallpaper)
            DispatchQueue.main.async { backdrop.contents = image }
        }
    }
}

final class ImageView: PictureView {
    /// Enough for a 6K display, without keeping a huge photo in memory.
    static let longestSide = 6144

    init(path: String) {
        super.init(.image(path), picture: CALayer())
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = loadImage(path, longestSide: Self.longestSide)
            DispatchQueue.main.async {
                self?.picture.contents = image
                self?.pictureSize = image.map { CGSize(width: $0.width, height: $0.height) }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

final class VideoView: PictureView {
    let player = AVQueuePlayer()
    private let looper: AVPlayerLooper

    init(path: String) {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        super.init(.video(path), picture: playerLayer)
        player.isMuted = true
        // Otherwise the display would never go to sleep.
        player.preventsDisplaySleepDuringVideoPlayback = false
        Task { @MainActor [weak self] in
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) else { return }
            let shown = CGRect(origin: .zero, size: size).applying(turn)
            self?.pictureSize = shown.size
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var playing: Bool {
        didSet { if playing { player.play() } else { player.pause() } }
    }
}
