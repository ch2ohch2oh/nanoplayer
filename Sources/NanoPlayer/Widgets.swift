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

/// Brass on neutral black. Gold is the only color, and marks what matters: your place in a file, what is playing
/// and what is chosen. Other text and icons stay white, so they are easy to see over any film.
enum Theme {
    static let gold = color(0xEDBB4B)
    static let goldLit = color(0xF6CF73)
    static let black = color(0x0A0A0A)
    static let surface = color(0x1A1A1B)
    static let panel = color(0x1C1C1D, 0.97)
    static let window = color(0x141415)
    static let option = color(0xD0D0D2)
    static let quiet = color(0xB4B4B6)
    static func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    /// The unfilled part of a slider or progress bar. The dark base reaches a point past the edge,
    /// so the bar keeps its shape and gold stands out even over a white scene.
    static func drawTrack(_ r: NSRect) {
        let radius = r.height / 2
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: -1), xRadius: radius + 1, yRadius: radius + 1).fill()
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }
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
            fill(lit ? Theme.goldLit : Theme.gold)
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
            if active { mark("checkmark", 10, 16, Theme.gold) } else if goesBack { mark("chevron.left", 10, 15, .white) }
            if opens { mark("chevron.right", 9, r.maxX - 13, Theme.quiet) }
            let right = r.maxX - (opens ? 22 : 10)
            let noteAttr: [NSAttributedString.Key: Any] = [.font: Theme.font(12), .foregroundColor: Theme.quiet]
            let noteWidth = min(130, ceil((note as NSString).size(withAttributes: noteAttr).width))
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            var textX: CGFloat = checkable ? 30 : 10, reserved: CGFloat = 0
            if let progress {
                textX = 10
                let track = NSRect(x: r.maxX - 10 - 112 - 72, y: r.midY - 1.5, width: 72, height: 3)
                Theme.drawTrack(track)
                Theme.gold.setFill(); NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: 72 * progress, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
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
        let dark = Theme.black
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
        layer!.backgroundColor = Theme.window.withAlphaComponent(0.92).cgColor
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
