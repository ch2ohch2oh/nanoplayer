import AppKit
import NanoCore

/// What you see before anything is open.
final class StartView: NSView {
    private let heading = label("Drop something to play", 26, .bold)
    private let hint = label("Videos, songs or whole folders. Paste a link with ⌘V.", 13, .regular, Theme.secondary)
    private let openButton = FlatButton(.solid, "Open File…  ⌘O", help: "Open file")
    private let recentLabel = label("Recent", 12, .semibold, Theme.secondary)
    private var rows: [FlatButton] = []
    var onOpen: () -> Void = {}
    var onResume: (URL) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        openButton.onClick = { [weak self] in self?.onOpen() }
        [heading, hint, openButton, recentLabel].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Night-blue dunes, back to front. Heights are for a window 450 points tall.
    private static let dunes: [(height: CGFloat, swing: CGFloat, shift: CGFloat, color: NSColor)] = [
        (150, 34, 0.4, NSColor(srgbRed: 0.169, green: 0.208, blue: 0.278, alpha: 0.5)),
        (100, 28, 2.3, NSColor(srgbRed: 0.133, green: 0.165, blue: 0.224, alpha: 0.75)),
        (52, 22, 4.4, NSColor(srgbRed: 0.094, green: 0.114, blue: 0.157, alpha: 0.95)),
    ]
    override var isOpaque: Bool { true }
    override func draw(_ dirty: NSRect) {
        let night = NSColor(srgbRed: 0.106, green: 0.129, blue: 0.188, alpha: 1), ground = NSColor(srgbRed: 0.071, green: 0.082, blue: 0.114, alpha: 1)
        NSGradient(starting: ground, ending: night)!.draw(in: bounds, angle: 90)
        let w = bounds.width, k = bounds.height / 450
        for d in Self.dunes {
            let p = NSBezierPath()
            p.move(to: .zero)
            for x in stride(from: 0, to: w + 4, by: 4) {
                let wave = sin(x / w * 4.4 + d.shift) + 0.35 * sin(x / w * 9 + d.shift * 2)
                p.line(to: NSPoint(x: x, y: (d.height + d.swing * wave) * k))
            }
            p.line(to: NSPoint(x: w + 4, y: 0))
            p.close()
            NSGraphicsContext.saveGraphicsState()
            p.addClip()
            // Lit along the crest, melting into the ground below.
            NSGradient(starting: d.color, ending: ground.withAlphaComponent(d.color.alphaComponent))!
                .draw(from: NSPoint(x: 0, y: (d.height + d.swing) * k), to: NSPoint(x: 0, y: (d.height - 90) * k),
                      options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Older versions saved some titles with the file's ending.
    static func name(_ title: String) -> String {
        let t = title as NSString
        return MediaKind.playableExtensions.contains(t.pathExtension.lowercased()) ? t.deletingPathExtension : title
    }
    static func left(_ seconds: Double) -> String {
        let m = max(1, Int((seconds / 60).rounded()))
        return m < 60 ? "\(m) min left" : m % 60 == 0 ? "\(m / 60) hr left" : "\(m / 60) hr \(m % 60) min left"
    }

    func reload() {
        rows.forEach { $0.removeFromSuperview() }
        rows = Store.forStart().map { r in
            let b = FlatButton(.row, Self.name(r.title)) { [weak self] in self?.onResume(URL(fileURLWithPath: r.path)) }
            b.note = r.duration.map { r.progress > 0 ? Self.left($0 * (1 - r.progress)) : TimeCode.format($0) } ?? ""
            b.checkable = false
            if r.progress > 0 { b.progress = r.progress }
            addSubview(b)
            return b
        }
                needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = min(bounds.width - 80, 560), x = (bounds.width - w) / 2
        // The heading always keeps clear of the title bar; a short window shows fewer files.
        let clear: CGFloat = 40, below: CGFloat = 24, top: CGFloat = 113, list: CGFloat = 52, row: CGFloat = 34
        let shown = max(0, min(rows.count, Int((bounds.height - clear - top - list - below) / row)))
        recentLabel.isHidden = shown == 0
        for (i, r) in rows.enumerated() { r.isHidden = i >= shown }
        let block = top + (shown == 0 ? 0 : list + CGFloat(shown) * row)
        var y = bounds.height - max(clear, (bounds.height - block) / 2)
        // Labels draw their text 2 points in; this lines it up with the button and the rows.
        y -= 32; heading.frame = NSRect(x: x - 2, y: y, width: w, height: 32)
        y -= 25; hint.frame = NSRect(x: x - 2, y: y, width: w, height: 17)
        y -= 56; openButton.frame = NSRect(x: x, y: y, width: 138, height: 36)
        y -= 44; recentLabel.frame = NSRect(x: x - 2, y: y, width: w, height: 16)
        y -= 8
        for r in rows { y -= row; r.frame = NSRect(x: x - 10, y: y, width: w + 20, height: row - 2) }
    }
}
