import AppKit

/// A dark pop-up that stacks rows and scrolls if the window is too short for them.
final class MenuPanel: Panel {
    private let scroll = NSScrollView()
    private let content = FlippedView()
    private(set) var wantedHeight: CGFloat = 0

    init() {
        super.init()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        // A tall menu can reach under the title bar, which would otherwise push its rows down.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = content
        addSubview(scroll)
        setAccessibilityRole(.group)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setRows(_ rows: [(NSView, CGFloat)], width: CGFloat, keepScroll: Bool = false) {
        let offset = keepScroll ? scroll.contentView.bounds.origin : .zero
        content.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 6
        for (v, h) in rows {
            v.frame = NSRect(x: 6, y: y, width: width - 12, height: h)
            content.addSubview(v)
            y += h
        }
        wantedHeight = y + 6
        content.frame = NSRect(x: 0, y: 0, width: width, height: wantedHeight)
        content.scroll(offset)
    }
    override func layout() { super.layout(); scroll.frame = bounds }
}

/// Rows for a menu. Everything starts and ends on the same two edges, 10 points inside the row.
enum MenuRows {
    /// `gap` is extra space above, which ties a heading to what follows it.
    static func heading(_ text: String, gap: CGFloat = 0) -> (NSView, CGFloat) {
        let v = NSView(), l = label(text, 11, .medium, Theme.quiet)
        l.frame = NSRect(x: 8, y: 4, width: 220, height: 14)
        v.addSubview(l)
        return (v, 23 + gap)
    }

    static func divider() -> (NSView, CGFloat) {
        let v = HairlineView()
        return (v, 13)
    }

    /// One slim control: a faint track with a soft highlight on the chosen option.
    static func segments(_ items: [(String, Bool, () -> Void)], width: CGFloat) -> (NSView, CGFloat) {
        let v = NSView(), track = NSView(frame: NSRect(x: 10, y: 0, width: width - 20, height: 28))
        track.wantsLayer = true
        track.layer!.cornerRadius = 8
        track.layer!.cornerCurve = .continuous
        track.layer!.backgroundColor = NSColor.white.withAlphaComponent(0.07).cgColor
        v.addSubview(track)
        // Widths follow the words, so short and long options get equal breathing room.
        let words = items.map { ceil(($0.0 as NSString).size(withAttributes: [.font: Theme.font(12, .medium)]).width) }
        let pad = (width - 24 - words.reduce(0, +)) / CGFloat(items.count)
        var x: CGFloat = 12
        for (item, word) in zip(items, words) {
            let b = FlatButton(.segment, item.0, item.2)
            b.active = item.1
            if item.1 { b.setAccessibilityValue("Selected") }
            b.frame = NSRect(x: x, y: 2, width: word + pad, height: 24)
            x += word + pad
            v.addSubview(b)
        }
        return (v, 28)
    }

    static func item(_ title: String, note: String = "", on: Bool = false, checkable: Bool = true, opens: Bool = false, goesBack: Bool = false, _ action: @escaping () -> Void) -> (NSView, CGFloat) {
        let b = FlatButton(.row, title, action)
        b.checkable = checkable
        b.opens = opens
        b.goesBack = goesBack
        b.note = note
        b.active = on
        if on { b.setAccessibilityValue("Selected") }
        return (b, 26)
    }

    static func stepper(_ title: String, value: String, less: @escaping () -> Void, more: @escaping () -> Void, width: CGFloat) -> (NSView, CGFloat) {
        let v = NSView(), l = label(title), n = label(value, 12, .regular, Theme.quiet)
        let minus = FlatButton(.icon, symbol: "minus", size: 10, help: "\(title), less", less), plus = FlatButton(.icon, symbol: "plus", size: 10, help: "\(title), more", more)
        l.frame = NSRect(x: 28, y: 5, width: 100, height: 16)
        n.alignment = .center
        plus.frame = NSRect(x: width - 29, y: 0, width: 26, height: 26)
        n.frame = NSRect(x: width - 83, y: 5, width: 54, height: 15)
        minus.frame = NSRect(x: width - 109, y: 0, width: 26, height: 26)
        [l, n, minus, plus].forEach(v.addSubview)
        return (v, 26)
    }
}

final class HairlineView: NSView {
    override func draw(_ r: NSRect) {
        NSColor.white.withAlphaComponent(0.1).setFill()
        NSRect(x: 10, y: 6, width: bounds.width - 20, height: 0.5).fill()
    }
}
