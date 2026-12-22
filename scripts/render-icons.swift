// Turns the drawings in Icons/*.svg into Icons/*.png, 1024 pixels with transparent corners.
// Run it after changing a drawing: swift scripts/render-icons.swift
import AppKit

let icons = URL(fileURLWithPath: "Icons")
let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }

for svg in try FileManager.default.contentsOfDirectory(at: icons, includingPropertiesForKeys: nil) where svg.pathExtension == "svg" {
    // Quick Look renders the SVG filters that NSImage leaves out, but on a white background.
    let look = Process()
    look.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
    look.arguments = ["-t", "-s", "1024", "-o", work.path, svg.path]
    look.standardOutput = FileHandle.nullDevice
    look.standardError = FileHandle.nullDevice
    try look.run()
    look.waitUntilExit()
    let drawing = NSImage(data: try Data(contentsOf: work.appendingPathComponent(svg.lastPathComponent + ".png")))!

    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    // One pixel inside the drawn edge, so that no white shows through.
    NSBezierPath(roundedRect: NSRect(x: 101, y: 101, width: 822, height: 822), xRadius: 185, yRadius: 185).addClip()
    drawing.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    NSGraphicsContext.current!.flushGraphics()
    let png = svg.deletingPathExtension().appendingPathExtension("png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: png)
    print("Rendered \(png.lastPathComponent)")
}
