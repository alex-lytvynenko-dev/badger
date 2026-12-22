// Draws the app icon, a badger looking out of a tunnel, as an .iconset folder.
// Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
}
func arch(_ x: CGFloat, _ base: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSBezierPath {
    let p = NSBezierPath(), r = w / 2
    p.move(to: NSPoint(x: x - r, y: base))
    p.line(to: NSPoint(x: x - r, y: base + h - r))
    p.appendArc(withCenter: NSPoint(x: x, y: base + h - r), radius: r, startAngle: 180, endAngle: 0, clockwise: true)
    p.line(to: NSPoint(x: x + r, y: base))
    p.close()
    return p
}

/// Drawn on a 1024 canvas, with the usual margin around the rounded square.
func drawIcon() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    tile.addClip()
    NSGradient(starting: color(0x2FA36B), ending: color(0x14603F))!.draw(in: tile, angle: -90)

    color(0xD9C7A3).setFill(); arch(512, 100, 660, 700).fill()      // stone rim
    let hole = arch(512, 100, 540, 640)
    NSGradient(starting: color(0x3A2C22), ending: color(0x120C08))!.draw(in: hole, angle: 90)

    // Badger
    let black = color(0x1E1E20), white = color(0xFAF7F0)
    for side in [-1.0, 1.0] as [CGFloat] {
        black.setFill(); oval(512 + side * 150, 520, 110, 110).fill()
        white.setFill(); oval(512 + side * 154, 528, 58, 58).fill()
    }
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 512, y: 580))
    head.curve(to: NSPoint(x: 712, y: 390), controlPoint1: NSPoint(x: 640, y: 580), controlPoint2: NSPoint(x: 712, y: 500))
    head.curve(to: NSPoint(x: 512, y: 150), controlPoint1: NSPoint(x: 712, y: 270), controlPoint2: NSPoint(x: 590, y: 150))
    head.curve(to: NSPoint(x: 312, y: 390), controlPoint1: NSPoint(x: 434, y: 150), controlPoint2: NSPoint(x: 312, y: 270))
    head.curve(to: NSPoint(x: 512, y: 580), controlPoint1: NSPoint(x: 312, y: 500), controlPoint2: NSPoint(x: 384, y: 580))
    white.setFill(); head.fill()

    NSGraphicsContext.saveGraphicsState()
    head.addClip()
    for side in [-1.0, 1.0] as [CGFloat] {
        let stripe = NSBezierPath()
        stripe.move(to: NSPoint(x: 512 + side * 50, y: 600))
        stripe.curve(to: NSPoint(x: 512 + side * 40, y: 215), controlPoint1: NSPoint(x: 512 + side * 62, y: 450), controlPoint2: NSPoint(x: 512 + side * 50, y: 320))
        stripe.curve(to: NSPoint(x: 512 + side * 160, y: 600), controlPoint1: NSPoint(x: 512 + side * 150, y: 300), controlPoint2: NSPoint(x: 512 + side * 175, y: 430))
        stripe.close()
        black.setFill(); stripe.fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    for side in [-1.0, 1.0] as [CGFloat] {
        white.setFill(); oval(512 + side * 100, 400, 52, 52).fill()
        black.setFill(); oval(512 + side * 98, 400, 30, 30).fill()
    }
    black.setFill(); oval(512, 206, 104, 72).fill()
    NSColor(white: 1, alpha: 0.5).setFill(); oval(496, 220, 28, 14).fill()
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        drawIcon()
        NSGraphicsContext.current!.flushGraphics()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
