import AppKit

/// Artwork for music that has none: the app icon's low sun over black water, in a gold a step dimmer than the seek bar's.
final class NoCoverView: NSView {
    /// From the top of the sun down to the horizon.
    private static let gold = [0xDDAB40, 0xB08228]
    private let sky = CAGradientLayer(), water = CAGradientLayer(), sun = CAGradientLayer()
    private let reflections = [CALayer(), CALayer()]
    private let name = label("", 22, .semibold, NSColor(white: 1, alpha: 0.94)), detail = label("", 13, .regular, NSColor(white: 1, alpha: 0.65))
    private var title = ""
    /// Only the water, as a quiet background for the mini player.
    var mini = false { didSet { if mini != oldValue { needsLayout = true } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for g in [sky, water, sun] {
            g.startPoint = CGPoint(x: 0.5, y: 1)
            g.endPoint = CGPoint(x: 0.5, y: 0)
        }
        sky.colors = [0x0B0B0B, 0x1B1B1B].map { Theme.color($0).cgColor }
        water.colors = [0x101010, 0x080808].map { Theme.color($0).cgColor }
        // Only the top half shows, so its shading ends at the horizon.
        sun.colors = Self.gold.map { Theme.color($0).cgColor }
        sun.locations = [0, 0.5]
        for (l, alpha) in zip(reflections, [0.42, 0.22]) { l.backgroundColor = Theme.color(Self.gold[1], alpha).cgColor }
        // The water covers the lower half of the sun.
        for l in [sky, sun, water] + reflections { layer!.addSublayer(l) }
        name.maximumNumberOfLines = 3
        name.cell?.wraps = true
        name.cell?.truncatesLastVisibleLine = true
        addSubview(name); addSubview(detail)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(title: String, artist: String, album: String) {
        self.title = title
        detail.stringValue = [artist, album].filter { !$0.isEmpty }.joined(separator: " · ")
        detail.isHidden = detail.stringValue.isEmpty
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width - 36, bottom: CGFloat = 95
        // A title too long for one line gets smaller type and up to three lines.
        for size in [22, 19] as [CGFloat] {
            name.font = .systemFont(ofSize: size, weight: .semibold)
            name.stringValue = title
            if name.sizeThatFits(NSSize(width: w, height: 400)).height < size * 1.5 { break }
        }
        let h = name.sizeThatFits(NSSize(width: w, height: 400)).height
        detail.frame = NSRect(x: 18, y: bottom, width: w, height: 17)
        name.frame = NSRect(x: 18, y: detail.isHidden ? bottom : bottom + 20, width: w, height: h)

        // The horizon rises for a long title, so the reflections never run into it.
        // Everything grows with the window; at 400 points the sun is 80 wide.
        let k = bounds.height / 400, r = 40 * k, x = bounds.midX
        let horizon = mini ? bounds.height : max(206 * k, name.frame.maxY + 44).rounded()
        name.isHidden = mini
        detail.isHidden = mini || detail.stringValue.isEmpty
        for l in [sun] + reflections { l.isHidden = mini }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sky.frame = CGRect(x: 0, y: horizon, width: bounds.width, height: max(0, bounds.height - horizon))
        water.frame = CGRect(x: 0, y: 0, width: bounds.width, height: horizon)
        sun.frame = CGRect(x: x - r, y: horizon - r, width: 2 * r, height: 2 * r)
        sun.cornerRadius = r
        for (l, (drop, width)) in zip(reflections, [(13, 52), (23, 28)] as [(CGFloat, CGFloat)]) {
            l.frame = CGRect(x: x - width * k / 2, y: horizon - drop * k, width: width * k, height: 3 * k)
            l.cornerRadius = 1.5 * k
        }
        CATransaction.commit()
    }
}
