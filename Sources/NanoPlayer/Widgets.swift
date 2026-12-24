import AppKit

/// Dark frosted glass behind menus and pop-ups, with a hairline edge and a soft shadow.
class Panel: NSView {
    private let clip = NSView(), blur = NSVisualEffectView(), tint = NSView()
    private let radius: CGFloat
    /// Solid where something large would otherwise show through.
    var solid = false { didSet { paint() } }
    init(radius: CGFloat = 12) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        layer!.shadowColor = NSColor.black.cgColor
        layer!.shadowOpacity = 0.28
        layer!.shadowRadius = 14
        layer!.shadowOffset = CGSize(width: 0, height: -5)
        clip.wantsLayer = true
        clip.layer!.cornerRadius = radius
        clip.layer!.cornerCurve = .continuous
        clip.layer!.masksToBounds = true
        clip.layer!.borderWidth = 0.5
        clip.layer!.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        blur.material = .hudWindow
        blur.blendingMode = .withinWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        tint.wantsLayer = true
        for v in [blur, tint] as [NSView] { v.autoresizingMask = [.width, .height]; clip.addSubview(v) }
        clip.autoresizingMask = [.width, .height]
        addSubview(clip)
        paint()
    }
    private func paint() { tint.layer!.backgroundColor = Theme.surface.withAlphaComponent(solid ? 1 : 0.8).cgColor }
    override func layout() {
        super.layout()
        layer!.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with e: NSEvent) {}

    /// Fades in rather than popping.
    func reveal() {
        isHidden = false
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
    }
}

enum Theme {
    static let surface = NSColor(srgbRed: 0.102, green: 0.11, blue: 0.13, alpha: 1)
    static let quiet = NSColor(srgbRed: 0.741, green: 0.757, blue: 0.788, alpha: 1)
    static let option = NSColor(srgbRed: 0.82, green: 0.831, blue: 0.855, alpha: 1)
    static let panel = NSColor(srgbRed: 0.11, green: 0.125, blue: 0.153, alpha: 0.97)
    static let window = NSColor(srgbRed: 0.09, green: 0.106, blue: 0.129, alpha: 1)
    static let secondary = NSColor(srgbRed: 0.714, green: 0.737, blue: 0.776, alpha: 1)
    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }
}

/// Text that never takes clicks from the button or picture beneath it.
final class PassiveLabel: NSTextField {
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

func label(_ text: String = "", _ size: CGFloat = 13, _ weight: NSFont.Weight = .regular, _ color: NSColor = .white) -> NSTextField {
    let l = PassiveLabel(labelWithString: text)
    l.font = Theme.font(size, weight)
    l.textColor = color
    l.lineBreakMode = .byTruncatingTail
    return l
}

extension NSString {
    func drawCentered(in r: NSRect, font: NSFont, color: NSColor) {
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let s = size(withAttributes: a)
        draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2), withAttributes: a)
    }
}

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

/// The one button type in the app: an icon, a small pill, a segment, a menu row or a solid button.
final class FlatButton: NSButton {
    enum Look { case icon, chip, segment, row, solid }
    let look: Look
    var symbol = "" { didSet { needsDisplay = true } }
    var symbolSize: CGFloat = 15
    /// The widest of a button's symbols. They all start where it does, so the part they share stays put.
    var widestSymbol: String?
    /// A row that leads to another list, and one that leads back.
    var opens = false, goesBack = false
    var note = ""
    /// Leaves room on the left for a check mark.
    var checkable = true
    var progress: Double?
    var active = false { didSet { needsDisplay = true } }
    var onClick: () -> Void = {}
    private var hovering = false

    init(_ look: Look, _ text: String = "", symbol: String = "", size: CGFloat = 15, help: String = "", _ onClick: @escaping () -> Void = {}) {
        self.look = look
        super.init(frame: .zero)
        self.symbol = symbol
        symbolSize = size
        title = text
        self.onClick = onClick
        isBordered = false
        refusesFirstResponder = true
        target = self
        action = #selector(fire)
        describe(help.isEmpty ? text : help)
        if look != .icon { toolTip = nil }
    }
    required init?(coder: NSCoder) { fatalError() }

    func describe(_ help: String) { toolTip = help; setAccessibilityLabel(help) }
    @objc private func fire() { onClick() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        syncHover()
    }
    /// Buttons can move under a still pointer (the window resizes, a menu is rebuilt) without any exit event.
    func syncHover() {
        let inside = window.map { $0.isKeyWindow && !isHiddenOrHasHiddenAncestor && bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
        if inside != hovering { hovering = inside; needsDisplay = true }
    }
    override func mouseEntered(with e: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with e: NSEvent) { hovering = false; needsDisplay = true }

    override func draw(_ dirty: NSRect) {
        let r = bounds
        let radius: CGFloat = look == .row || look == .segment ? 6 : 8
        func fill(_ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
        let lit = hovering && isEnabled
        switch look {
        case .icon:
            if active { fill(.white.withAlphaComponent(0.2)) } else if lit { fill(.white.withAlphaComponent(0.14)) }
            if let img = Icon.image(symbol, size: symbolSize) {
                let s = img.size, widest = widestSymbol.flatMap { Icon.image($0, size: symbolSize)?.size.width } ?? s.width
                img.draw(in: NSRect(x: r.midX - widest / 2, y: r.midY - s.height / 2, width: s.width, height: s.height),
                         from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.4, respectFlipped: true, hints: nil)
            }
        case .chip:
            // Plain words, as quiet as the icons beside them; a box only on hover, like any other button.
            if lit { fill(.white.withAlphaComponent(0.14)) }
            (title as NSString).drawCentered(in: r, font: Theme.font(12 * r.height / 32, .medium), color: .white)
        case .segment:
            if active || lit { fill(.white.withAlphaComponent(active ? 0.16 : 0.06)) }
            (title as NSString).drawCentered(in: r, font: Theme.font(12, .medium), color: active || lit ? .white : Theme.option)
        case .solid:
            fill(lit ? NSColor(white: 0.9, alpha: 1) : .white)
            (title as NSString).drawCentered(in: r, font: Theme.font(13, .semibold), color: Theme.window)
        case .row:
            if lit { fill(.white.withAlphaComponent(0.08)) }
            let font = Theme.font(13), y = r.midY - 8
            /// Centered on `x` and on the row.
            func mark(_ name: String, _ size: CGFloat, _ x: CGFloat, _ color: NSColor) {
                guard let img = Icon.image(name, size: size, weight: .semibold, color: color) else { return }
                img.draw(in: NSRect(x: x - img.size.width / 2, y: r.midY - img.size.height / 2, width: img.size.width, height: img.size.height),
                         from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            if active { mark("checkmark", 10, 16, .white) } else if goesBack { mark("chevron.left", 10, 15, .white) }
            if opens { mark("chevron.right", 9, r.maxX - 13, Theme.quiet) }
            let right = r.maxX - (opens ? 22 : 10)
            let noteAttr: [NSAttributedString.Key: Any] = [.font: Theme.font(12), .foregroundColor: Theme.quiet]
            let noteWidth = min(130, ceil((note as NSString).size(withAttributes: noteAttr).width))
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            var textX: CGFloat = checkable ? 30 : 10, reserved: CGFloat = 0
            if let progress {
                textX = 10
                let track = NSRect(x: r.maxX - 10 - 112 - 72, y: r.midY - 1.5, width: 72, height: 3)
                NSColor.white.withAlphaComponent(0.25).setFill(); NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
                NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: 72 * progress, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
                reserved = 112 + 72 - noteWidth
            }
            (note as NSString).draw(in: NSRect(x: right - noteWidth, y: y, width: noteWidth + 1, height: 18),
                                    withAttributes: noteAttr.merging([.paragraphStyle: p]) { $1 })
            (title as NSString).draw(in: NSRect(x: textX, y: y, width: right - 10 - textX - noteWidth - reserved, height: 18),
                                     withAttributes: [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: p])
        }
    }
}

/// A soft fade behind the title or the controls. Never takes clicks.
final class Shade: NSView {
    private let gradient = CAGradientLayer()
    init(top: Bool) {
        super.init(frame: .zero)
        wantsLayer = true
        let dark = NSColor(srgbRed: 0.03, green: 0.04, blue: 0.055, alpha: 1)
        gradient.colors = [0.7, 0.66, 0.58, 0.34, 0.13, 0.03, 0].map { dark.withAlphaComponent($0).cgColor }
        // Eased, so the fade has no visible edge.
        gradient.locations = [0, 0.3, 0.55, 0.7, 0.83, 0.93, 1]
        gradient.startPoint = CGPoint(x: 0.5, y: top ? 1 : 0)
        gradient.endPoint = CGPoint(x: 0.5, y: top ? 0 : 1)
        layer!.addSublayer(gradient)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        gradient.frame = bounds
        CATransaction.commit()
    }
}

/// A small message near the top of the window, optionally with one button.
final class Banner: NSView {
    private let text = label("", 13, .medium)
    private let button = FlatButton(.solid)
    private var hide: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer!.backgroundColor = NSColor(srgbRed: 0.08, green: 0.094, blue: 0.118, alpha: 0.92).cgColor
        layer!.cornerRadius = 12
        addSubview(text); addSubview(button)
        alphaValue = 0
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ message: String, button title: String? = nil, seconds: Double = 1.3, _ action: @escaping () -> Void = {}) {
        text.stringValue = message
        button.title = title ?? ""
        button.setAccessibilityLabel(title)
        button.isHidden = title == nil
        button.needsDisplay = true
        button.onClick = { [weak self] in self?.dismiss(); action() }
        isHidden = false
        alphaValue = 1
        superview?.needsLayout = true
        hide?.cancel()
        // An endless message stays until it is dismissed or replaced.
        if seconds.isFinite {
            let work = DispatchWorkItem { [weak self] in self?.dismiss() }
            hide = work
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func dismiss() {
        hide?.cancel()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; animator().alphaValue = 0 }) { [weak self] in
            if self?.alphaValue == 0 { self?.isHidden = true }
        }
    }

    func place(in area: NSRect, top: CGFloat) {
        let t = text.intrinsicContentSize
        let maxText = area.width - 60 - (button.isHidden ? 0 : 110)
        let tw = min(ceil(t.width) + 4, maxText), bw: CGFloat = button.isHidden ? 0 : 96
        let w = 16 + tw + (bw > 0 ? 12 + bw + 6 : 16), h: CGFloat = bw > 0 ? 44 : 36
        frame = NSRect(x: area.midX - w / 2, y: area.maxY - top - h, width: w, height: h)
        text.frame = NSRect(x: 16, y: (h - t.height) / 2, width: tw, height: t.height)
        button.frame = NSRect(x: 16 + tw + 12, y: 6, width: bw, height: 32)
    }
    override func mouseDown(with e: NSEvent) {}
}

/// Marks the window as a place to let go of a dragged file.
final class DropHint: NSView {
    private let text = label("", 17, .semibold)
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer!.backgroundColor = Theme.window.withAlphaComponent(0.82).cgColor
        text.alignment = .center
        addSubview(text)
        alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    func show(_ message: String?) {
        if let message { text.stringValue = message }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = message == nil ? 0 : 1 }
    }
    override func layout() {
        super.layout()
        let h = text.intrinsicContentSize.height
        text.frame = NSRect(x: 20, y: bounds.midY - h / 2, width: bounds.width - 40, height: h)
        needsDisplay = true
    }
    override func draw(_ r: NSRect) {
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: 14, dy: 14), xRadius: 12, yRadius: 12)
        edge.lineWidth = 1.5
        NSColor.white.withAlphaComponent(0.5).setStroke()
        edge.stroke()
    }
}

class FlippedView: NSView { override var isFlipped: Bool { true } }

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
