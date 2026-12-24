import AppKit

enum Icon {
    // Two icons are drawn here instead of taken from Apple's symbols.
    /// Apple has no plain captions box, only a speech bubble.
    static let captions = "nano.captions"
    /// Apple squeezes the 1 into a corner, where it's hard to read. This one has it in the middle.
    static let loop = "nano.loop"

    static func image(_ name: String, size: CGFloat, weight: NSFont.Weight = .medium, color: NSColor = .white) -> NSImage? {
        if name == captions { return captionsBox(size / 14, color) }
        if name == loop { return loopOne(size / 15, color) }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [color])))
    }

    /// Two arrows chasing each other around a 1.
    private static func loopOne(_ k: CGFloat, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 19 * k, height: 17 * k), flipped: false) { _ in
            color.set()
            // Drawn around the middle, so the second arrow is the first one turned half way.
            let toMiddle = NSAffineTransform()
            toMiddle.translateX(by: 9.5 * k, yBy: 8.5 * k)
            toMiddle.scale(by: k)
            toMiddle.concat()
            let right: CGFloat = 7.75, top: CGFloat = 5.6, corner: CGFloat = 3.6
            for _ in 0..<2 {
                let line = NSBezierPath()
                line.lineWidth = 1.4
                line.lineCapStyle = .round
                line.move(to: NSPoint(x: -right, y: -0.6))
                line.line(to: NSPoint(x: -right, y: top - corner))
                line.appendArc(withCenter: NSPoint(x: corner - right, y: top - corner), radius: corner, startAngle: 180, endAngle: 90, clockwise: true)
                line.line(to: NSPoint(x: right - 3.8, y: top))
                line.stroke()
                let head = NSBezierPath()
                head.lineWidth = 0.7
                head.lineJoinStyle = .round
                head.move(to: NSPoint(x: right - 4, y: top + 2))
                head.line(to: NSPoint(x: right - 1.1, y: top))
                head.line(to: NSPoint(x: right - 4, y: top - 2))
                head.close()
                head.fill()
                head.stroke()
                let halfTurn = NSAffineTransform()
                halfTurn.rotate(byDegrees: 180)
                halfTurn.concat()
            }
            let one = NSBezierPath()
            one.lineWidth = 1.35
            one.lineCapStyle = .round
            one.lineJoinStyle = .round
            one.move(to: NSPoint(x: -1.05, y: 1.2))
            one.line(to: NSPoint(x: 0.6, y: 2.4))
            one.line(to: NSPoint(x: 0.6, y: -2.4))
            one.stroke()
            return true
        }
    }

    /// Two lines of text low in a screen, as heavy as a medium symbol.
    private static func captionsBox(_ k: CGFloat, _ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 18 * k, height: 15 * k), flipped: false) { _ in
            color.set()
            let line = 1.4 * k
            let screen = NSBezierPath(roundedRect: NSRect(x: 1 * k + line / 2, y: 1 * k + line / 2, width: 16 * k - line, height: 13 * k - line), xRadius: 2.6 * k, yRadius: 2.6 * k)
            screen.lineWidth = line
            screen.stroke()
            for (x, y, w) in [(4, 6.7, 6), (11.2, 6.7, 2.8), (4, 4, 2.8), (8, 4, 6)] as [(CGFloat, CGFloat, CGFloat)] {
                NSBezierPath(roundedRect: NSRect(x: x * k, y: y * k, width: w * k, height: line), xRadius: line / 2, yRadius: line / 2).fill()
            }
            return true
        }
    }
}
