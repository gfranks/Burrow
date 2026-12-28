import AVFoundation
import AppKit
import MetalKit
import ScreenSaver

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: Any = "") {
    print(ok ? "ok   " : "FAIL ", name, detail)
    if !ok { failures += 1 }
}
/// Handles app events too: without them, windows never learn that they are visible.
func wait(_ seconds: Double) {
    let end = Date(timeIntervalSinceNow: seconds)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
}
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
NSApp.finishLaunching()

// Settings
let suite = "local.burrow.tests", defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
let preferences = Preferences(defaults: defaults)
preferences.settings.perDisplay = true
preferences.settings["A"] = .video("/tmp/a.mp4")
preferences.settings["B"] = .scene(.waves)
check("settings survive relaunch", Preferences(defaults: defaults).settings == preferences.settings)
check("a new display uses the shared wallpaper", preferences.settings["C"] == .scene(.gradient))
preferences.settings.advance(displays: ["A", "B"])
check("next scene, per display", preferences.settings["A"] == .scene(.gradient) && preferences.settings["B"] == .scene(.gradient))
preferences.settings.perDisplay = false
preferences.settings.advance(displays: ["A", "B"])
check("next scene, shared", preferences.settings["A"] == .scene(.stars) && preferences.settings["B"] == .scene(.stars))
var old = try! JSONSerialization.jsonObject(with: defaults.data(forKey: "settings")!) as! [String: Any]
old["matchLockScreen"] = nil
defaults.set(try! JSONSerialization.data(withJSONObject: old), forKey: "settings")
check("settings from version 1.0 still load", Preferences(defaults: defaults).settings == preferences.settings)
preferences.settings.folder = "/tmp/elsewhere"
preferences.settings.wallpaper = .image("/tmp/a.png")
check("folder and picture survive relaunch", Preferences(defaults: defaults).settings == preferences.settings)
check("the library follows the chosen folder", preferences.settings.libraryFolder.path == "/tmp/elsewhere" && Settings().libraryFolder == Library.standardFolder)
preferences.settings.placements["A"] = .fit
check("placement survives relaunch", Preferences(defaults: defaults).settings.placements == ["A": .fit])
let wide = CGRect(x: 0, y: 0, width: 3440, height: 1440), hd = CGSize(width: 3840, height: 2160)
check("fit shows it all, in the middle", Placement.fit.frame(for: hd, in: wide) == CGRect(x: 440, y: 0, width: 2560, height: 1440))
check("fill covers the display from the middle, top or bottom", [Placement.fill, .top, .bottom].map { $0.frame(for: hd, in: wide) } == [-247.5, -495, 0].map { CGRect(x: 0, y: $0, width: 3440, height: 1935) })
preferences.settings.forget(.image("/tmp/a.png"))
check("a trashed wallpaper is replaced", preferences.settings.wallpaper == .scene(.gradient))
defaults.removePersistentDomain(forName: suite)

// Scenes
let renderer = try Renderer()
func render(_ scene: Scene, _ seconds: Double, _ width: Int = 1720, _ height: Int = 720) -> [UInt8] {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: width, height: height, mipmapped: false)
    d.usage = .renderTarget
    d.storageMode = .shared
    let texture = renderer.device.makeTexture(descriptor: d)!, pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].storeAction = .store
    let buffer = renderer.queue.makeCommandBuffer()!
    renderer.encode(scene, seconds: seconds, size: CGSize(width: width, height: height), pass: pass, into: buffer)
    buffer.commit()
    buffer.waitUntilCompleted()
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    return bytes
}
func difference(_ a: [UInt8], _ b: [UInt8]) -> Double { zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) }
for scene in Scene.allCases {
    let start = render(scene, 0), later = render(scene, 10), end = render(scene, Renderer.loopSeconds - 0.001)
    check("\(scene.title) draws", Set(start).count > 40, Set(start).count)
    check("\(scene.title) moves", difference(start, later) > 0.2, difference(start, later))
    check("\(scene.title) loops without a seam", difference(start, end) < 0.1, difference(start, end))
    if CommandLine.arguments.count > 1 {
        var bytes = render(scene, 20)
        for i in stride(from: 0, to: bytes.count, by: 4) { bytes.swapAt(i, i + 2) }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1720, pixelsHigh: 720, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 1720 * 4, bitsPerPixel: 32)!
        rep.bitmapData!.update(from: bytes, count: bytes.count)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/\(scene.rawValue).png"))
    }
}

// A one second clip
let clip = URL(fileURLWithPath: NSTemporaryDirectory() + "burrow-test.mov")
try? FileManager.default.removeItem(at: clip)
let writer = try AVAssetWriter(outputURL: clip, fileType: .mov)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
writer.add(input)
writer.startWriting()
writer.startSession(atSourceTime: .zero)
for frame in 0..<30 {
    var pixels: CVPixelBuffer?
    CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &pixels)
    while !input.isReadyForMoreMediaData { wait(0.01) }
    adaptor.append(pixels!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
}
input.markAsFinished()
var written = false
writer.finishWriting { DispatchQueue.main.async { written = true } }
while !written { wait(0.05) }

// Library
let files = FileManager.default, scratch = files.temporaryDirectory.appendingPathComponent("burrow-tests-\(UUID().uuidString)")
let folder = scratch.appendingPathComponent("Library"), source = scratch.appendingPathComponent("Source")
try files.createDirectory(at: source, withIntermediateDirectories: true)
/// Red on top, blue below, with a see-through strip on the left if asked.
func picture(_ name: String, _ width: Int, _ height: Int, type: String, orientation: Int = 1, clear: Bool = false) -> URL {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: clear ? width / 4 : 0, y: height / 2, width: width, height: height / 2))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); context.fill(CGRect(x: clear ? width / 4 : 0, y: 0, width: width, height: height / 2))
    let url = source.appendingPathComponent(name), out = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil)!
    CGImageDestinationAddImage(out, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    CGImageDestinationFinalize(out)
    return url
}
let photo = picture("Photo 10.jpg", 640, 360, type: "public.jpeg"), sideways = picture("Photo 9.heic", 640, 360, type: "public.heic", orientation: 6)
let clear = picture("clear.png", 640, 360, type: "public.png", clear: true)
let text = source.appendingPathComponent("notes.txt")
try Data("hello".utf8).write(to: text)
check("an empty or missing folder is an empty library", Library.items(in: folder).isEmpty)
let added = try Library.add(photo, to: folder)
check("adding copies and keeps the original", added == .image(folder.path + "/Photo 10.jpg") && files.contentsEqual(atPath: photo.path, andPath: added.file!.path))
let again = try Library.add(photo, to: folder)
check("a second file with the same name doesn't replace the first", again == .image(folder.path + "/Photo 10 2.jpg"))
check("adding a file that's already there changes nothing", try Library.add(added.file!, to: folder) == added && Library.items(in: folder).count == 2)
_ = try Library.add(sideways, to: folder)
_ = try Library.add(clip, to: folder)
check("other kinds of file are refused", (try? Library.add(text, to: folder)) == nil && (try? Library.add(source, to: folder)) == nil)
try files.copyItem(at: text, to: folder.appendingPathComponent("notes.txt"))
try files.createDirectory(at: folder.appendingPathComponent("folder.mp4"), withIntermediateDirectories: true)
let listed = Library.items(in: folder).map(\.wallpaper.title)
check("lists only videos and pictures, in order", listed == ["burrow-test", "Photo 9", "Photo 10", "Photo 10 2"], listed)
check("no half-copied files are left", try files.contentsOfDirectory(atPath: folder.path).allSatisfy { !$0.hasSuffix(".partial") })
let turned = loadImage(sideways.path, longestSide: 4000)
check("pictures are shown the right way up", turned.map { [$0.width, $0.height] } == [360, 640], turned.map { "\($0.width) x \($0.height)" } ?? "none")
check("large pictures are scaled down", loadImage(photo.path, longestSide: 320)?.width == 320)
check("transparency is flattened", loadImage(clear.path, longestSide: 640)?.alphaInfo == .noneSkipLast)
let thumbnails = Thumbnails(renderer: renderer)
var previews: [Bool]?
Task {
    var made: [Bool] = []
    for item in Library.items(in: folder) + [Library.Item(wallpaper: .scene(.stars))] { made.append(await thumbnails.image(for: item) != nil) }
    let result = made
    await MainActor.run { previews = result }
}
while previews == nil { wait(0.05) }
check("everything gets a preview", previews == [true, true, true, true, true], previews!)

// Lock screen pictures
for wallpaper in [Wallpaper.scene(.waves), .image(photo.path), .image("/nonexistent.png"), .video(clip.path), .video("/nonexistent.mp4")] {
    let image = LockScreen.still(of: wallpaper, size: CGSize(width: 640, height: 360), renderer: renderer)
    check("still of \(wallpaper.title)", (image?.width ?? 0) >= 320, image.map { "\($0.width) x \($0.height)" } ?? "none")
}

func colour(_ image: CGImage, _ x: Double, _ y: Double) -> [Int] {
    let c = NSBitmapImageRep(cgImage: image).colorAt(x: Int(Double(image.width) * x), y: Int(Double(image.height) * y))!.usingColorSpace(.sRGB)!
    return [c.redComponent, c.greenComponent, c.blueComponent].map { Int($0 * 255) }
}
// The picture is red above blue, and twice as tall as fits here.
let band = CGSize(width: 1280, height: 360)
let kept = [Placement.top, .bottom, .fit].map { LockScreen.still(of: .image(photo.path), placement: $0, size: band, renderer: renderer)! }
check("placed stills are the display's size", kept.allSatisfy { $0.width == 1280 && $0.height == 360 })
let (high, low) = (colour(kept[0], 0.5, 0.9), colour(kept[1], 0.5, 0.1))
check("top keeps the top, bottom keeps the bottom", high[0] > 200 && high[2] < 60 && low[2] > 200 && low[0] < 60, (high, low))
let (inside, beside) = (colour(kept[2], 0.5, 0.1), colour(kept[2], 0.05, 0.1))
check("fit has a darker copy at the sides", inside[0] > 200 && beside[0] > 80 && beside[0] < inside[0] - 20, (inside, beside))
check("each placement has its own still", Set(Placement.allCases.map { LockScreen.file(for: added, placement: $0, size: band) }).count == 4)

// Screen saver, loaded the way macOS does it
if let path = ProcessInfo.processInfo.environment["BURROW_SAVER"] {
    let saverClass = Bundle(path: path)?.principalClass as? ScreenSaverView.Type
    let saver = saverClass.flatMap { $0.init(frame: NSRect(x: 0, y: 0, width: 640, height: 360), isPreview: false) }
    check("screen saver loads", saver != nil)
    if let saver {
        let window = NSWindow(contentRect: saver.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = saver
        window.orderFront(nil)
        saver.startAnimation()
        wait(0.5)
        check("screen saver shows the wallpaper", saver.subviews.first?.frame.size == saver.frame.size, saver.subviews.first.map { "\(type(of: $0))" } ?? "nothing")
        saver.stopAnimation()
        check("screen saver stops", saver.subviews.isEmpty)
        window.close()
    }
}

// Live windows, one per display
for screen in NSScreen.screens {
    let window = WallpaperWindow(), name = screen.localizedName
    window.show(.scene(.waves), on: screen, framesPerSecond: 30, renderer: renderer)
    wait(0.5)
    check("\(name): fills the display", window.frame == screen.frame, window.frame)
    let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[String: Any]])?.first
    let drawn = (info?["kCGWindowBounds"] as? [String: Double]).map { CGSize(width: $0["Width"]!, height: $0["Height"]!) }
    check("\(name): macOS shows it at full size", drawn == screen.frame.size, drawn ?? "no window")
    check("\(name): sits below desktop icons", window.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow)))
    let visible = window.occlusionState.contains(.visible)
    window.update(allowed: false)
    if visible { check("\(name): shows a picture while paused", (window.contentView as! SceneView).frames == 1) }
    window.update(allowed: true)
    check("\(name): plays only when visible", window.isPlaying == visible, visible ? "visible" : "covered")
    let scene = window.contentView as! SceneView
    scene.playing = true
    wait(1)
    let ran = scene.seconds
    if visible { check("\(name): animates", ran > 0.7, ran) }
    window.update(allowed: false)
    wait(0.5)
    check("\(name): pauses", !window.isPlaying && scene.seconds - ran < 0.1)
    window.show(.video("/nonexistent.mp4"), on: screen, framesPerSecond: 30, renderer: renderer)
    check("\(name): missing video falls back to a scene", window.contentView is SceneView)
    window.show(.video(clip.path), on: screen, framesPerSecond: 30, renderer: renderer)
    let video = window.contentView as! VideoView
    wait(0.5)
    window.show(.video(clip.path), placement: .fit, on: screen, framesPerSecond: 30, renderer: renderer)
    let fitted = Placement.fit.frame(for: CGSize(width: 320, height: 180), in: CGRect(origin: .zero, size: screen.frame.size))
    check("\(name): changing to fit keeps the video going", window.contentView === video && video.picture.frame == fitted && !video.picture.isHidden, video.picture.frame)
    wait(0.5)
    check("\(name): fit has a backdrop", video.backdrop.contents != nil && !video.backdrop.isHidden)
    var wraps = 0, last = 0.0
    video.playing = true
    for _ in 0..<60 {
        wait(0.05)
        let now = video.player.currentTime().seconds
        if now < last - 0.3 { wraps += 1 }
        last = now
    }
    check("\(name): video loops", wraps >= 1, wraps)
    let doomed = try Library.add(photo, to: folder)
    window.show(doomed, on: screen, framesPerSecond: 30, renderer: renderer)
    wait(0.5)
    check("\(name): shows a picture", (window.contentView as? ImageView)?.picture.contents != nil)
    let bin = scratch.appendingPathComponent("bin")
    try files.moveItem(at: doomed.file!, to: bin)
    try files.copyItem(at: photo, to: doomed.file!)
    wait(1)
    check("\(name): a replaced file is loaded again", (window.contentView as? ImageView)?.picture.contents != nil)
    try files.removeItem(at: bin)
    try files.removeItem(at: doomed.file!)
    wait(1)
    check("\(name): a deleted file falls back to a scene", window.contentView is SceneView)
    window.close()
}
try? files.removeItem(at: clip)
try? files.removeItem(at: scratch)
print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
