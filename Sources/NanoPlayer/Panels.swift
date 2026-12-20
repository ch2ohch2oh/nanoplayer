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

/// Large title on a color taken from the album name, for music that has no artwork.
final class NoCoverView: NSView {
    private static let colors: [NSColor] = [0x6B3F4F, 0x2F5270, 0x3F5B45, 0x6A4A2E, 0x4E4672, 0x285A5E].map {
        NSColor(srgbRed: CGFloat($0 >> 16) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
    }
    private let name = label("", 46, .bold), detail = label("", 15, .medium, NSColor(white: 1, alpha: 0.9))
    private var title = ""

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        name.maximumNumberOfLines = 3
        name.cell?.wraps = true
        name.cell?.truncatesLastVisibleLine = true
        addSubview(name); addSubview(detail)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(title: String, artist: String, album: String) {
        self.title = title
        let key = (album.nonEmpty ?? artist.nonEmpty ?? title).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        layer!.backgroundColor = Self.colors[key % Self.colors.count].cgColor
        detail.stringValue = [artist, album].filter { !$0.isEmpty }.joined(separator: " · ")
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width - 40, bottom: CGFloat = 104
        // Long titles step down in size until they fit in three lines.
        for size in [46, 38, 31, 25] as [CGFloat] {
            name.attributedStringValue = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.white, .kern: -0.02 * size])
            let longest = title.split(separator: " ").map { NSAttributedString(string: String($0), attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]).size().width }.max() ?? 0
            let h = name.attributedStringValue.boundingRect(with: NSSize(width: w - 6, height: 2000), options: .usesLineFragmentOrigin).height
            if size == 25 || (longest < w - 6 && h <= size * 1.25 * 3) { break }
        }
        let h = min(name.sizeThatFits(NSSize(width: w, height: 400)).height, bounds.height - bottom - 70)
        detail.frame = NSRect(x: 20, y: bottom, width: w, height: 20)
        name.frame = NSRect(x: 18, y: bottom + 28, width: w, height: h)
    }
}

/// What you see before anything is open.
final class StartView: NSView {
    private let heading = label("Drop something to play", 26, .bold)
    private let hint = label("Drag in a video, a song or a whole folder. You can also paste a link with ⌘V.", 13, .regular, Theme.secondary)
    private let openButton = FlatButton(.solid, "Open File…  ⌘O", help: "Open file")
    private let continueLabel = label("Continue", 12, .semibold, Theme.secondary)
    private var rows: [FlatButton] = []
    var onOpen: () -> Void = {}
    var onResume: (URL) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer!.backgroundColor = Theme.window.cgColor
        hint.maximumNumberOfLines = 2
        hint.cell?.wraps = true
        openButton.onClick = { [weak self] in self?.onOpen() }
        [heading, hint, openButton, continueLabel].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    static func left(_ seconds: Double) -> String {
        let m = max(1, Int((seconds / 60).rounded()))
        return m < 60 ? "\(m) min left" : m % 60 == 0 ? "\(m / 60) hr left" : "\(m / 60) hr \(m % 60) min left"
    }

    func reload() {
        rows.forEach { $0.removeFromSuperview() }
        rows = Store.recents.filter { $0.progress > 0 && FileManager.default.fileExists(atPath: $0.path) }.prefix(3).map { r in
            let b = FlatButton(.row, r.title) { [weak self] in self?.onResume(URL(fileURLWithPath: r.path)) }
            b.note = r.duration.map { Self.left($0 * (1 - r.progress)) } ?? ""
            b.progress = r.progress
            addSubview(b)
            return b
        }
        continueLabel.isHidden = rows.isEmpty
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = min(bounds.width - 80, 560), x = (bounds.width - w) / 2
        let block: CGFloat = 130 + (rows.isEmpty ? 0 : 60 + CGFloat(rows.count) * 40)
        var y = (bounds.height + block) / 2 - 32
        heading.frame = NSRect(x: x, y: y, width: w, height: 32); y -= 40
        hint.frame = NSRect(x: x, y: y, width: w, height: 34); y -= 46
        openButton.frame = NSRect(x: x, y: y, width: 138, height: 36); y -= 48
        continueLabel.frame = NSRect(x: x, y: y, width: w, height: 16); y -= 8
        for r in rows { y -= 40; r.frame = NSRect(x: x - 10, y: y, width: w + 20, height: 38) }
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
