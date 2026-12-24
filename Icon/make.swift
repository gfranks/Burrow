// Draws the app icon. Usage: make <output.iconset>
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func oval(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
}

/// Artwork on a 1024-point canvas, following the macOS icon grid.
func draw() {
    let context = NSGraphicsContext.current!.cgContext
    let tile = rounded(100, 100, 824, 824, 185)
    NSGradient(colors: [color(0xFF8A5C), color(0xB03A8C), color(0x1B1B52)], atLocations: [0, 0.4, 1], colorSpace: .sRGB)!
        .draw(in: tile, angle: 90)
    tile.addClip()

    for (x, y, d) in [(220.0, 800.0, 16.0), (330, 690, 10), (512, 850, 14), (700, 800, 10), (806, 700, 18), (212, 600, 10), (840, 560, 10)] {
        color(0xFFFFFF, 0.9).setFill()
        oval(x, y, d, d).fill()
    }
    // Hill, with the burrow's opening in front of it.
    color(0x4B2A6B).setFill()
    oval(512, 150, 1150, 560).fill()
    color(0x170D2B).setFill()
    let hole = oval(512, 300, 500, 200)
    hole.fill()

    context.saveGState()
    // The rabbit shows only above the front edge of the hole.
    let above = NSBezierPath(rect: NSRect(x: 100, y: 300, width: 824, height: 624))
    above.append(hole)
    above.addClip()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0x170D2B, 0.5).cgColor)
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    for (x, tilt) in [(422.0, 9.0), (602.0, -9.0)] {
        context.saveGState()
        context.translateBy(x: x, y: 480)
        context.rotate(by: tilt * .pi / 180)
        color(0xFFFFFF).setFill()
        rounded(-58, 0, 116, 300, 58).fill()
        color(0xFFB3C4).setFill()
        rounded(-28, 60, 56, 200, 28).fill()
        context.restoreGState()
    }
    color(0xFFFFFF).setFill()
    oval(512, 390, 370, 350).fill()
    context.endTransparencyLayer()
    context.setShadow(offset: .zero, blur: 0, color: nil)
    for x in [436.0, 588.0] {
        color(0x2A1033).setFill()
        oval(x, 440, 48, 60).fill()
        color(0xFFFFFF).setFill()
        oval(x + 8, 454, 16, 18).fill()
    }
    color(0xFF7A9A).setFill()
    oval(512, 386, 46, 32).fill()
    context.restoreGState()
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
