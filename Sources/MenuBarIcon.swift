import AppKit

/// Rabbit ears poking out of a burrow, matching the logo.
func menuBarIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        NSColor.black.set()
        for (x, tilt) in [(6.6, 9.0), (11.4, -9.0)] {
            let ear = NSBezierPath(roundedRect: NSRect(x: -1.6, y: 0, width: 3.2, height: 10), xRadius: 1.6, yRadius: 1.6)
            var transform = AffineTransform(translationByX: x, byY: 6.5)
            transform.rotate(byDegrees: tilt)
            ear.transform(using: transform)
            ear.fill()
        }
        let mound = NSBezierPath()
        mound.move(to: NSPoint(x: 1, y: 2))
        mound.curve(to: NSPoint(x: 17, y: 2), controlPoint1: NSPoint(x: 4, y: 9.5), controlPoint2: NSPoint(x: 14, y: 9.5))
        mound.close()
        mound.fill()
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Burrow"
    return image
}
