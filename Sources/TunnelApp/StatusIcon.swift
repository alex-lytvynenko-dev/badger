import AppKit
import TunnelCore

/// The menu bar indicator: a tunnel mouth. The shape, not only a color, tells the state,
/// so it works in light, dark and tinted menu bars.
///
/// - up: solid, with a cable running through
/// - connecting: outline with three dots
/// - down: outline with an exclamation mark
/// - off: empty outline
enum StatusIcon {
    @MainActor private static var cache: [OverallState: NSImage] = [:]

    @MainActor static func image(for state: OverallState) -> NSImage {
        if let image = cache[state] { return image }
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            draw(state)
            return true
        }
        image.isTemplate = true
        cache[state] = image
        return image
    }

    private static func arch(_ r: NSRect) -> NSBezierPath {
        let p = NSBezierPath(), radius = r.width / 2
        p.move(to: NSPoint(x: r.minX, y: r.minY))
        p.line(to: NSPoint(x: r.minX, y: r.maxY - radius))
        p.appendArc(withCenter: NSPoint(x: r.midX, y: r.maxY - radius), radius: radius, startAngle: 180, endAngle: 0, clockwise: true)
        p.line(to: NSPoint(x: r.maxX, y: r.minY))
        p.close()
        return p
    }

    private static func draw(_ state: OverallState) {
        NSColor.black.set()
        let mouth = arch(NSRect(x: 2.75, y: 1.75, width: 14.5, height: 14.5))
        mouth.lineWidth = 1.5
        mouth.lineJoinStyle = .round
        mouth.stroke()

        switch state {
        case .off:
            break
        case .up:
            mouth.fill()
            // Cut the cable out of the solid shape: a line with a plug at each end.
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            let cable = NSBezierPath()
            cable.move(to: NSPoint(x: 6.5, y: 7.5))
            cable.line(to: NSPoint(x: 13.5, y: 7.5))
            cable.lineWidth = 1.6
            cable.stroke()
            for x in [6.5, 13.5] { NSBezierPath(ovalIn: NSRect(x: x - 2, y: 5.5, width: 4, height: 4)).fill() }
        case .connecting:
            for x in [6.4, 10, 13.6] { NSBezierPath(ovalIn: NSRect(x: x - 1.1, y: 6.4, width: 2.2, height: 2.2)).fill() }
        case .down:
            NSBezierPath(roundedRect: NSRect(x: 9, y: 7.4, width: 2, height: 5.8), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(ovalIn: NSRect(x: 8.9, y: 4, width: 2.2, height: 2.2)).fill()
        }
    }
}
