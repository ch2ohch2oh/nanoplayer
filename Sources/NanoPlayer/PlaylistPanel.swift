import AppKit

/// The queue: filter, click to play, drag to reorder, ✕ to take out. Never touches files on disk.
final class PlaylistPanel: Panel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let field = NSSearchField()
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let empty = label("No matches", 13, .regular, Theme.quiet)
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
        name.textColor = current ? Theme.gold : .white
        mark.isHidden = !current
        mark.contentTintColor = Theme.gold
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
        (current ? Theme.gold.withAlphaComponent(0.13) : NSColor.white.withAlphaComponent(0.07)).setFill()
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
