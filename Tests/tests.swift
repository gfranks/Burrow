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

// Lock screen pictures
for wallpaper in [Wallpaper.scene(.waves), .video(clip.path), .video("/nonexistent.mp4")] {
    let image = LockScreen.still(of: wallpaper, size: CGSize(width: 640, height: 360), renderer: renderer)
    check("still of \(wallpaper.title)", (image?.width ?? 0) >= 320, image.map { "\($0.width) x \($0.height)" } ?? "none")
}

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
    var wraps = 0, last = 0.0
    video.playing = true
    for _ in 0..<60 {
        wait(0.05)
        let now = video.player.currentTime().seconds
        if now < last - 0.3 { wraps += 1 }
        last = now
    }
    check("\(name): video loops", wraps >= 1, wraps)
    window.close()
}
try? FileManager.default.removeItem(at: clip)
print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
