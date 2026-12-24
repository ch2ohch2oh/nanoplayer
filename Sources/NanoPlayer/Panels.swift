import AppKit
import NanoCore

/// Frame preview shown above the timeline while pointing at it.
final class HoverPreview: NSView {
    let image = NSImageView()
    private let text = label("", 12, .semibold)
    private var hasImage = false
    private let maxWidth: CGFloat = 208
    var imageSize = CGSize(width: 208, height: 117)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer!.backgroundColor = Theme.panel.cgColor
        layer!.cornerRadius = 8
        layer!.masksToBounds = true
        image.imageScaling = .scaleAxesIndependently
        text.alignment = .center
        addSubview(image); addSubview(text)
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    func fit(_ video: CGSize) {
        guard video.width > 0, video.height > 0 else { return }
        let k = min(maxWidth / video.width, 150 / video.height)
        imageSize = CGSize(width: (video.width * k).rounded(), height: (video.height * k).rounded())
    }

    func show(_ caption: String, picture: Bool, centre x: CGFloat, bottom y: CGFloat, within w: CGFloat) {
        text.stringValue = caption
        image.isHidden = !picture
        let tw = min(maxWidth, ceil(text.intrinsicContentSize.width) + 20)
        let width = picture ? max(imageSize.width, tw) : tw, ih = picture ? imageSize.height : 0
        frame = NSRect(x: min(max(8, x - width / 2), w - width - 8), y: y, width: width, height: ih + 26)
        image.frame = NSRect(x: (width - imageSize.width) / 2, y: 26, width: imageSize.width, height: ih)
        text.frame = NSRect(x: 6, y: 5, width: width - 12, height: 16)
        isHidden = false
    }
}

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

/// The queue: filter, click to play, drag to reorder, ✕ to take out. Never touches files on disk.
final class PlaylistPanel: Panel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let field = NSSearchField()
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let empty = label("No matches", 13, .regular, Theme.secondary)
    private var all: [QueueEntry] = []
    private var shown: [Int] = []
    private static let rowType = NSPasteboard.PasteboardType("com.nanoplayer.row")

    var onPlay: (Int) -> Void = { _ in }
    var onRemove: (Int) -> Void = { _ in }
    var onMove: (Int, Int) -> Void = { _, _ in }
    var onInsert: ([URL], Int) -> Void = { _, _ in }
    var onClose: () -> Void = {}

    init() {
        super.init()
        field.placeholderString = "Filter"
        field.delegate = self
        field.focusRingType = .none
        field.setAccessibilityLabel("Filter playlist")
        table.addTableColumn(NSTableColumn(identifier: .init("file")))
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.rowHeight = 30
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.refusesFirstResponder = true
        table.registerForDraggedTypes([Self.rowType, .fileURL])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setAccessibilityLabel("Playlist")
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        [field, scroll, empty].forEach(addSubview)
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    func open() {
        field.stringValue = ""
        reveal()
        refilter()
        scrollToCurrent()
    }
    private func scrollToCurrent() {
        layoutSubtreeIfNeeded()
        if let i = shown.firstIndex(where: { all[$0].current }) { table.scrollRowToVisible(min(i + 2, shown.count - 1)); table.scrollRowToVisible(i) }
    }

    func update(_ q: [QueueEntry]) {
        let moved = q.firstIndex(where: \.current) != all.firstIndex(where: \.current)
        all = q
        guard !isHidden else { return }
        refilter()
        if moved { scrollToCurrent() }
    }

    private func refilter() {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        shown = all.indices.filter { q.isEmpty || all[$0].title.localizedStandardContains(q) }
        empty.isHidden = !shown.isEmpty
        table.reloadData()
    }

    override func layout() {
        super.layout()
        let b = bounds
        field.frame = NSRect(x: 10, y: b.height - 36, width: b.width - 20, height: 26)
        scroll.frame = NSRect(x: 6, y: 6, width: b.width - 12, height: b.height - 48)
        empty.frame = NSRect(x: 18, y: b.height - 72, width: 200, height: 18)
        table.tableColumns[0].width = scroll.frame.width
    }

    @objc private func clicked() { if shown.indices.contains(table.clickedRow) { onPlay(shown[table.clickedRow]) } }
    func controlTextDidChange(_ n: Notification) { refilter() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { onClose(); return true }
        if sel == #selector(NSResponder.insertNewline(_:)), let first = shown.first, !field.stringValue.isEmpty { onPlay(first); return true }
        return false
    }

    func numberOfRows(in t: NSTableView) -> Int { shown.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let i = shown[row], cell = PlaylistCell()
        cell.set(all[i].title, current: all[i].current, removable: all.count > 1) { [weak self] in self?.onRemove(i) }
        return cell
    }

    // Reordering a filtered list would be a guess, so rows only drag when everything is visible.
    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard shown.count == all.count else { return nil }
        let p = NSPasteboardItem()
        p.setString(String(row), forType: Self.rowType)
        return p
    }
    func tableView(_ t: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        t.setDropRow(shown.count == all.count ? row : -1, dropOperation: shown.count == all.count ? .above : .on)
        return info.draggingSource as? NSTableView === t ? .move : .copy
    }
    func tableView(_ t: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let at = shown.count == all.count && row >= 0 ? row : all.count
        if let s = info.draggingPasteboard.string(forType: Self.rowType), let from = Int(s) {
            if at != from, at != from + 1 { onMove(from, at) }
            return true
        }
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        onInsert(urls, at)
        return true
    }
}

private final class PlaylistCell: NSTableCellView {
    private let name = label(), mark = NSImageView(image: NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)!)
    private let remove = FlatButton(.icon, symbol: "xmark", size: 10, help: "Remove from playlist")
    private var hovering = false { didSet { remove.isHidden = !hovering || !removable; needsDisplay = true } }
    private var removable = false, current = false

    func set(_ title: String, current: Bool, removable: Bool, _ onRemove: @escaping () -> Void) {
        self.current = current
        self.removable = removable
        name.stringValue = title
        name.toolTip = title
        name.font = Theme.font(13, current ? .semibold : .regular)
        mark.isHidden = !current
        mark.contentTintColor = .white
        mark.symbolConfiguration = .init(pointSize: 9, weight: .bold)
        remove.onClick = onRemove
        remove.isHidden = true
        [mark, name, remove].forEach(addSubview)
        setAccessibilityLabel(current ? "\(title), playing" : title)
    }
    override func layout() {
        super.layout()
        mark.frame = NSRect(x: 8, y: 7, width: 14, height: 16)
        name.frame = NSRect(x: 26, y: 6, width: bounds.width - 64, height: 18)
        remove.frame = NSRect(x: bounds.width - 34, y: 2, width: 26, height: 26)
    }
    override func draw(_ r: NSRect) {
        guard current || hovering else { return }
        NSColor.white.withAlphaComponent(current ? 0.12 : 0.07).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }
}
