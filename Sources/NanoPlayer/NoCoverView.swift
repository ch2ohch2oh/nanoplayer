import AppKit

/// Artwork for music that has none: the app icon's low sun over dark water, under a sky picked by the album name.
/// Kept dim, so it is never the bright thing in a dark room.
final class NoCoverView: NSView {
    /// Each pair runs from the top down.
    private struct Scene { let sky: [Int], water: [Int], sun: [Int] }
    private static let scenes = [
        Scene(sky: [0x181E29, 0x283347], water: [0x171C27, 0x10141D], sun: [0xB8966F, 0xA68159]), // night blue
        Scene(sky: [0x221A2A, 0x3D2A3B], water: [0x201925, 0x15111B], sun: [0xB58D7F, 0xA3776A]), // rose
        Scene(sky: [0x142327, 0x223A3E], water: [0x132125, 0x0E181B], sun: [0xB09D74, 0x9E895F]), // sea green
        Scene(sky: [0x1E1E31, 0x32324D], water: [0x1C1C2D, 0x131320], sun: [0xB59388, 0xA37B70]), // violet
    ]
    private static func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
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
        let key = (album.nonEmpty ?? artist.nonEmpty ?? title).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        let scene = Self.scenes[key % Self.scenes.count]
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sky.colors = scene.sky.map { Self.color($0) }
        water.colors = scene.water.map { Self.color($0) }
        // Only the top half shows, so its shading ends at the horizon.
        sun.colors = scene.sun.map { Self.color($0) }
        sun.locations = [0, 0.5]
        for (l, alpha) in zip(reflections, [0.32, 0.16]) { l.backgroundColor = Self.color(scene.sun[1], alpha) }
        CATransaction.commit()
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
