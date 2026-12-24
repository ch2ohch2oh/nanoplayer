import AppKit
import NanoCore

/// Everything inside the window: the picture, the controls over it, and all direct input.
final class PlayerView: NSView {
    enum Menu { case more, chapters, tracks }
    enum Mode { case start, video, audio }

    let player: Player
    private let video: VideoView
    private let noCover = NoCoverView(), start = StartView()
    private let topShade = Shade(top: true), bottomShade = Shade(top: false)
    private let titleLabel = label("", 13, .semibold)
    let bar = ControlBar()
    private let popup = MenuPanel(), playlist = PlaylistPanel()
    private let preview = HoverPreview(), banner = Banner(), dropHint = DropHint()
    private let spinner = NSProgressIndicator()
    private let thumbs = Thumbnailer()

    private(set) var mode = Mode.start
    private var openMenu: Menu?
    private var chromeShown = true
    private var chromeTimer: DispatchWorkItem?
    private var raisedSubs: Int?

    private var pressEvent: NSEvent?, pressConsumed = false
    private var pendingClick: DispatchWorkItem?
    private var spaceTimer: DispatchWorkItem?, spaceDown = false
    private var scrollAxis: NSUserInterfaceLayoutOrientation?, scrollStart = 0.0, scrollTravel: CGFloat = 0, scrollDuck: CGFloat = 0

    var onOpenPanel: () -> Void = {}
    var onFullScreen: () -> Void = {}
    var onKeepOnTop: () -> Void = {}
    var onMini: () -> Void = {}
    /// The slim music window: a title, the timeline and the buttons.
    private(set) var mini = false
    var contextMenu: () -> NSMenu? = { nil }
    /// Keeps the controls and the pointer in place while the right-click menu is up.
    var contextMenuOpen = false { didSet { if !contextMenuOpen { wake() } } }
    var isFullScreen: Bool { window?.styleMask.contains(.fullScreen) ?? false }

    init(player: Player) {
        self.player = player
        video = VideoView(mpv: player.mpv)
        super.init(frame: NSRect(x: 0, y: 0, width: 720, height: 480))
        wantsLayer = true
        layer!.backgroundColor = NSColor.black.cgColor
        titleLabel.alignment = .center
        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        spinner.appearance = NSAppearance(named: .darkAqua)
        for v in [video, noCover, topShade, bottomShade, titleLabel, spinner, bar, preview, popup, playlist, start, dropHint, banner] as [NSView] { addSubview(v) }
        popup.isHidden = true
        registerForDraggedTypes([.fileURL, .URL])
        wire()
        setMode(.start)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Wiring

    private func wire() {
        bar.play.onClick = { [weak self] in self?.player.togglePause() }
        bar.previous.onClick = { [weak self] in self?.player.previous() }
        bar.next.onClick = { [weak self] in self?.player.next() }
        bar.volume.onClick = { [weak self] in self?.player.toggleMute() }
        bar.volumeSlider.onChange = { [weak self] in self?.player.setVolume($0) }
        bar.tracks.onClick = { [weak self] in self?.toggle(.tracks) }
        bar.more.onClick = { [weak self] in self?.toggle(.more) }
        bar.resize.onClick = { [weak self] in self?.onFullScreen() }
        bar.speedChip.onClick = { [weak self] in self?.player.setSpeed(1) }
        bar.loop.onClick = { [weak self] in self?.player.stopLooping(); self?.say("Loop off") }
        bar.onGoTo = { [weak self] in self?.player.seek(to: $0, exact: true) }
        bar.onMessage = { [weak self] in self?.say($0) }
        bar.onEditingEnded = { [weak self] in self?.focus(); self?.wake() }
        bar.timeline.onScrub = { [weak self] t, done in self?.player.seek(to: t, exact: done) }
        bar.timeline.onHover = { [weak self] in self?.showPreview($0) }
        thumbs.onImage = { [weak self] image in
            guard let self else { return }
            self.preview.image.image = NSImage(cgImage: image, size: self.preview.imageSize)
        }
        playlist.onPlay = { [weak self] in self?.player.playQueue(at: $0) }
        playlist.onMove = { [weak self] in self?.player.move($0, to: $1) }
        playlist.onInsert = { [weak self] in self?.player.insert($0, at: $1) }
        playlist.onClose = { [weak self] in self?.closePanels() }
        playlist.onRemove = { [weak self] i in
            guard let self, self.player.queue.indices.contains(i) else { return }
            let gone = self.player.queue[i]
            guard let url = mediaURL(gone.path) else { return }
            self.player.remove(at: i)
            self.say("Removed \(gone.title)", button: "Undo", seconds: 6) { [weak self] in
                self?.player.insert([url], at: i)
            }
        }
        start.onOpen = { [weak self] in self?.onOpenPanel() }
        start.onResume = { [weak self] in self?.player.open([$0]) }
    }

    func setMode(_ m: Mode) {
        mode = m
        let audio = m == .audio
        start.isHidden = m != .start
        if m == .start { start.reload() }
        bar.audio = audio
        playlist.solid = audio
        bar.isHidden = m == .start
        topShade.isHidden = m != .video
        arrange()
        player.set("panscan", audio ? "1" : "0")
        raisedSubs = nil
        closePanels()
        refresh()
        wake()
    }

    /// Shows what fits this kind of file and this window size.
    private func arrange() {
        mini = mode == .audio && MusicWindow.isMini(height: bounds.height)
        let cover = mode == .audio && player.hasCover && !mini
        noCover.isHidden = mode != .audio || cover
        noCover.mini = mini
        bar.showsInfo = cover
        bar.slim = mini
        bar.more.isHidden = mini
        if !mini { bar.pointed = nil }
        bar.needsLayout = true
        bottomShade.isHidden = !(mode == .video || cover)
        titleLabel.isHidden = !(mode == .video || mini)
        titleLabel.stringValue = player.title
        needsLayout = true
    }

    func refresh() {
        bar.update(player)
        bar.tick(player)
        arrange()
        noCover.show(title: player.title, artist: player.artist, album: player.album)
        playlist.update(player.queue)
        if let openMenu { build(openMenu, keepScroll: true) }
        player.buffering ? spinner.startAnimation(nil) : spinner.stopAnimation(nil)
        preview.fit(player.videoSize)
        needsLayout = true
        if !player.isPlaying { wake() } else if chromeShown, chromeTimer == nil { wake() }
    }
    func tick() { if chromeShown { bar.tick(player) } }

    func say(_ text: String, button: String? = nil, seconds: Double = 1.3, _ action: @escaping () -> Void = {}) {
        banner.show(text, button: button, seconds: seconds, action)
    }
    func focus() { window?.makeFirstResponder(self) }

    // MARK: Layout

    override func layout() {
        super.layout()
        let b = bounds
        if mode == .audio, mini != MusicWindow.isMini(height: b.height) {
            arrange()
            if mini { closePanels() }
        }
        bar.scale = isFullScreen && mode == .video ? 1.25 : 1
        bar.fullScreen = isFullScreen
        for v in [video, noCover, start, dropHint] as [NSView] { v.frame = b }
        let h = bar.height
        bar.frame = NSRect(x: 0, y: 0, width: b.width, height: h)
        bottomShade.frame = NSRect(x: 0, y: 0, width: b.width, height: h * 1.6)
        topShade.frame = NSRect(x: 0, y: b.height - 64, width: b.width, height: 64)
        // Centered, with room for the window buttons on the left and as much on the right.
        let side: CGFloat = mini ? 80 : 90
        titleLabel.frame = NSRect(x: side, y: b.height - (mini ? Self.miniTitle + 8.5 : 25), width: max(0, b.width - 2 * side), height: 17)
        if mini {
            // The artist joins the title only when both fit.
            titleLabel.stringValue = player.artist.isEmpty ? player.title : "\(player.title) · \(player.artist)"
            if titleLabel.intrinsicContentSize.width > titleLabel.frame.width { titleLabel.stringValue = player.title }
        }
        placeWindowButtons()
        spinner.frame = NSRect(x: b.midX - 16, y: b.midY - 16, width: 32, height: 32)
        // Pop-ups open above the timeline, so it stays visible and usable.
        let panelY = bar.controlsHeight, room = b.height - panelY - 40
        if let m = openMenu {
            // On the right only the title is in the way; on the left, the window buttons.
            let mh = min(popup.wantedHeight, m == .tracks ? room : b.height - panelY - 8)
            popup.frame = NSRect(x: m == .tracks ? 16 : b.width - 276, y: panelY, width: 260, height: mh)
        }
        playlist.frame = mode == .audio
            ? NSRect(x: 8, y: 84, width: b.width - 16, height: b.height - 84 - 36)
            : NSRect(x: b.width - 336, y: panelY, width: 320, height: min(room, max(120, CGFloat(player.queue.count) * 30 + 50)))
        banner.place(in: b, top: mini ? 7 : 44)
        bar.layoutSubtreeIfNeeded()
        bar.syncHover()
    }

    // MARK: Showing and hiding the controls

    private var holdChrome: Bool {
        guard mode == .video else { return true }
        return !player.isPlaying || openMenu != nil || !playlist.isHidden || bar.volumeSlider.dragging || bar.isEditingTime || !preview.isHidden || contextMenuOpen
            || (window?.isKeyWindow == true && bar.frame.contains(mouse) && bar.bounds.height > 0)
    }
    private var mouse: NSPoint { convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil) }

    func wake(for seconds: Double = 2.2) {
        chromeTimer?.cancel()
        if !chromeShown { bar.tick(player) }
        setChrome(true)
        let work = DispatchWorkItem { [weak self] in self?.rest() }
        chromeTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    private func rest() {
        chromeTimer = nil
        if holdChrome { if mode == .video, player.isPlaying { wake(for: 1) }; return }
        setChrome(false)
        if bounds.contains(mouse), window?.isKeyWindow == true { NSCursor.setHiddenUntilMouseMoves(true) }
    }
    private func setChrome(_ on: Bool) {
        // Subtitles lift above the controls and drop back when they leave.
        let raise = mode == .video && on && bounds.height > 0 ? Int(100 - bar.height * 1.35 / bounds.height * 100) : 100
        if raise != raisedSubs { raisedSubs = raise; player.set("sub-pos", String(raise)) }
        guard on != chromeShown else { return }
        chromeShown = on
        NSAnimationContext.runAnimationGroup { c in
            c.duration = on ? 0.12 : 0.45
            for v in [bar, topShade, bottomShade, titleLabel] as [NSView] { v.animator().alphaValue = on ? 1 : 0 }
            if !isFullScreen { window?.standardWindowButton(.closeButton)?.superview?.animator().alphaValue = on ? 1 : 0 }
        }
    }

    // MARK: Window buttons

    /// From the top of the mini player to the middle of its title and window buttons.
    /// This leaves the three rows 37 points apart, with about as much space above them as below.
    private static let miniTitle: CGFloat = 25
    /// Where macOS puts them, noted before they are first moved.
    private var usualButtons: (bar: CGFloat, spots: [NSPoint])?

    /// The mini player has them level with its title and in line with the controls below.
    func placeWindowButtons() {
        guard !isFullScreen, mini || usualButtons != nil, let window else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        guard buttons.count == 3, let holder = buttons[0].superview?.superview, let frame = holder.superview else { return }
        if usualButtons == nil { usualButtons = (holder.frame.height, buttons.map(\.frame.origin)) }
        guard let usual = usualButtons else { return }
        let height = mini ? 2 * Self.miniTitle : usual.bar
        holder.frame = NSRect(x: 0, y: frame.bounds.height - height, width: frame.bounds.width, height: height)
        for (b, spot) in zip(buttons, usual.spots) {
            b.setFrameOrigin(mini ? NSPoint(x: 18 + spot.x - usual.spots[0].x, y: (height - b.frame.height) / 2) : spot)
        }
        if !mini { usualButtons = nil }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { wake(); bar.syncHover() }
    override func mouseEntered(with e: NSEvent) { wake() }
    override func mouseExited(with e: NSEvent) { bar.syncHover(); if chromeShown { wake(for: 0.5) } }

    // MARK: Pop-ups

    func closePanels() {
        openMenu = nil
        popup.isHidden = true
        if !playlist.isHidden { playlist.isHidden = true; focus() }
        bar.more.active = false
        bar.tracks.active = false
        wake()
    }
    private var panelOpen: Bool { openMenu != nil || !playlist.isHidden }

    func toggle(_ m: Menu) {
        // The playlist and chapters open from ⋯ too, so pressing it again closes them.
        let same = m == .more ? openMenu == .more || openMenu == .chapters || !playlist.isHidden : openMenu == m
        closePanels()
        if !same { show(m) }
    }
    private func show(_ m: Menu) {
        openMenu = m
        bar.more.active = m != .tracks
        bar.tracks.active = m == .tracks
        build(m)
        if popup.isHidden { popup.reveal() }
        needsLayout = true
    }
    func togglePlaylist() {
        let wasOpen = !playlist.isHidden
        closePanels()
        guard !wasOpen, player.queue.count > 1 else { return }
        if mini { onMini() }
        playlist.open()
        bar.more.active = true
        needsLayout = true
    }

    private func build(_ m: Menu, keepScroll: Bool = false) {
        let w: CGFloat = 260, p = player
        var rows: [(NSView, CGFloat)] = []
        switch m {
        case .more:
            rows.append(MenuRows.heading("Speed"))
            rows.append(MenuRows.segments([0.75, 1, 1.25, 1.5, 2].map { v in (Speed.label(v), abs(p.speed - v) < 0.001, { p.setSpeed(v) }) }, width: w - 12))
            rows.append(MenuRows.heading("When this ends", gap: 8))
            rows.append(MenuRows.segments(EndMode.allCases.map { e in (e.label, p.endMode == e, { p.setEndMode(e) }) }, width: w - 12))
            let list = p.queue.count > 1, chapters = !p.chapters.isEmpty, music = mode == .audio
            rows.append((NSView(), list || chapters || music ? 4 : 6))
            if list || chapters || music { rows.append(MenuRows.divider()) }
            if list { rows.append(MenuRows.item("Playlist", note: "\(p.queue.count) files", checkable: false, opens: true) { [weak self] in self?.togglePlaylist() }) }
            if chapters { rows.append(MenuRows.item("Chapters", note: p.chapterTitle ?? "", checkable: false, opens: true) { [weak self] in self?.show(.chapters) }) }
            if music { rows.append(MenuRows.item("Mini Player", note: "⇧⌘M", checkable: false) { [weak self] in self?.closePanels(); self?.onMini() }) }
        case .chapters:
            rows.append(MenuRows.item("Back", goesBack: true) { [weak self] in self?.show(.more) })
            for (i, c) in p.chapters.enumerated() {
                rows.append(MenuRows.item(c.title, note: TimeCode.format(c.time), on: i == p.chapterIndex) { [weak self] in
                    p.seek(to: c.time, exact: true); self?.closePanels()
                })
            }
        case .tracks:
            let subs = p.tracks.filter { $0.type == "sub" }, audio = p.tracks.filter { $0.type == "audio" }
            rows.append(MenuRows.heading("Subtitles"))
            rows.append(MenuRows.item("Off", on: !subs.contains(where: \.selected)) { [weak self] in p.select("sid", nil); self?.closePanels() })
            for t in subs { rows.append(MenuRows.item(t.title, note: t.detail, on: t.selected) { [weak self] in p.select("sid", t.id); self?.closePanels() }) }
            rows.append(MenuRows.item("Add subtitle file…") { [weak self] in self?.closePanels(); self?.addSubtitles() })
            if subs.contains(where: \.selected) {
                let d = p.subDelay, sign = d > 0.04 ? "+" : d < -0.04 ? "−" : ""
                rows.append(MenuRows.stepper("Timing", value: String(format: "%@%.1f s", sign, abs(d)), less: { p.setSubDelay(d - 0.1) }, more: { p.setSubDelay(d + 0.1) }, width: w - 12))
                rows.append(MenuRows.stepper("Text size", value: "\(Int((p.subScale * 100).rounded()))%", less: { p.setSubScale(p.subScale - 0.1) }, more: { p.setSubScale(p.subScale + 0.1) }, width: w - 12))
            }
            rows.append(MenuRows.divider())
            rows.append(MenuRows.heading("Audio"))
            if audio.isEmpty { rows.append(MenuRows.item("No audio") {}) }
            for t in audio { rows.append(MenuRows.item(t.title, note: t.detail, on: t.selected) { [weak self] in p.select("aid", t.id); self?.closePanels() }) }
        }
        popup.setRows(rows, width: w, keepScroll: keepScroll)
        needsLayout = true
    }

    func addSubtitles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = MediaKind.subtitleExtensions.compactMap { .init(filenameExtension: $0) }
        panel.directoryURL = player.url?.deletingLastPathComponent()
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] r in if r == .OK { self?.player.open(panel.urls) } }
    }

    private func showPreview(_ at: (Double, CGFloat)?) {
        bar.pointed = mini ? at?.0 : nil
        guard let (t, x) = at, !panelOpen, !mini else { preview.isHidden = true; return }
        let picture = mode == .video && player.isLocal && player.videoSize.width > 0
        let chapter = player.chapters.last { $0.time <= t }?.title
        let k = window?.backingScaleFactor ?? 2
        if picture, let path = player.path {
            thumbs.request(path: path, time: t, width: Int(preview.imageSize.width * k), height: Int(preview.imageSize.height * k))
        }
        preview.show([TimeCode.format(t), chapter].compactMap { $0 }.joined(separator: "  "), picture: picture,
                     centre: bar.timeline.frame.minX + x, bottom: bar.timeline.frame.maxY + 6, within: bounds.width)
    }

    // MARK: Pointer

    override var acceptsFirstResponder: Bool { true }

    override func menu(for e: NSEvent) -> NSMenu? { closePanels(); return contextMenu() }

    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.control) { rightMouseDown(with: e); return }
        pressEvent = e
        pressConsumed = false
        if bar.isEditingTime { focus(); pressConsumed = true } else if bar.endedEditing(with: e) { pressConsumed = true }
        if panelOpen { closePanels(); pressConsumed = true }
    }
    override func mouseDragged(with e: NSEvent) {
        guard let p = pressEvent, hypot(e.locationInWindow.x - p.locationInWindow.x, e.locationInWindow.y - p.locationInWindow.y) > 3 else { return }
        pressEvent = nil
        if !isFullScreen { window?.performDrag(with: p) }
    }
    override func mouseUp(with e: NSEvent) {
        guard pressEvent != nil else { return }
        pressEvent = nil
        guard !pressConsumed, mode != .start else { return }
        if e.clickCount == 2, mode == .video {
            // A quick double-click never pauses; a slow one undoes the pause it caused.
            if let c = pendingClick { c.cancel(); pendingClick = nil } else { player.togglePause() }
            onFullScreen()
        } else if e.clickCount == 1 {
            let work = DispatchWorkItem { [weak self] in self?.pendingClick = nil; self?.player.togglePause() }
            pendingClick = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (mode == .video ? min(0.22, NSEvent.doubleClickInterval) : 0), execute: work)
        }
    }

    override func scrollWheel(with e: NSEvent) {
        let at = convert(e.locationInWindow, from: nil)
        if mode == .start || panelOpen && (popup.frame.contains(at) || playlist.frame.contains(at)) || !e.momentumPhase.isEmpty { return }
        let natural: CGFloat = e.isDirectionInvertedFromDevice ? 1 : -1
        if e.phase.contains(.began) { scrollAxis = nil; scrollTravel = 0; scrollDuck = 0; scrollStart = player.time }
        if e.phase.isEmpty { changeVolume(Double(-e.scrollingDeltaY * natural) * (e.hasPreciseScrollingDeltas ? 0.3 : 2)); return }
        if scrollAxis == nil {
            scrollTravel += e.scrollingDeltaX * natural
            scrollDuck += e.scrollingDeltaY * natural
            guard max(abs(scrollTravel), abs(scrollDuck)) > 6 else { return }
            scrollAxis = abs(scrollTravel) > abs(scrollDuck) ? .horizontal : .vertical
            scrollTravel = 0
            return
        }
        if scrollAxis == .vertical { changeVolume(Double(-e.scrollingDeltaY * natural) * 0.3); return }
        scrollTravel += e.scrollingDeltaX * natural
        // A full swipe covers about a minute, less in short files.
        let target = scrollStart + Double(scrollTravel) * min(0.15, max(0.02, player.duration / 2000))
        let done = e.phase.contains(.ended) || e.phase.contains(.cancelled)
        player.seek(to: target, exact: done)
        wake()
    }
    private func changeVolume(_ d: Double) {
        guard abs(d) > 0.001 else { return }
        player.setVolume(player.volume + d)
        say("Volume \(Int(player.volume.rounded()))%")
    }

    // MARK: Keyboard

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control) { super.keyDown(with: e); return }
        if e.keyCode == 53 { // Esc
            if panelOpen { closePanels() } else if isFullScreen { onFullScreen() }
            return
        }
        guard mode != .start else { if e.charactersIgnoringModifiers?.lowercased() == "t" { onKeepOnTop() } else { super.keyDown(with: e) }; return }
        if e.keyCode == 49 { // Space: tap toggles, hold plays at double speed
            guard !e.isARepeat else { return }
            spaceDown = true
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.spaceDown else { return }
                self.player.holdSpeed(2)
                self.player.play()
                self.say("Playing at 2×", seconds: .infinity)
            }
            spaceTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            return
        }
        if !perform(key: e.charactersIgnoringModifiers ?? "") { super.keyDown(with: e) }
    }
    override func keyUp(with e: NSEvent) {
        guard e.keyCode == 49, spaceDown else { return }
        endSpace(toggle: true)
    }
    /// Also called when the window loses focus, so a held Space can't get stuck.
    func endSpace(toggle: Bool) {
        guard spaceDown else { return }
        spaceDown = false
        spaceTimer?.cancel()
        if player.releaseSpeed() { banner.dismiss() } else if toggle { player.togglePause() }
    }

    /// Runs a single-key command. The menu bar uses the same keys.
    @discardableResult
    func perform(key: String) -> Bool {
        func arrow(_ k: Int) -> String { String(UnicodeScalar(k)!) }
        switch key {
        case " ": player.togglePause()
        case arrow(NSLeftArrowFunctionKey): player.skip(-5); wake()
        case arrow(NSRightArrowFunctionKey): player.skip(5); wake()
        case arrow(NSUpArrowFunctionKey): changeVolume(5)
        case arrow(NSDownArrowFunctionKey): changeVolume(-5)
        case "[", "]":
            let s = Speed.next(after: player.speed, up: key == "]")
            player.setSpeed(s); say("Speed \(Speed.label(s))")
        case ",", ".": player.step(back: key == ",")
        case "S": if mode == .video { player.screenshot() }
        default:
            switch key.lowercased() {
            case "m": say(player.silent ? "Sound on" : "Muted"); player.toggleMute()
            case "f": if mode == .video || isFullScreen { onFullScreen() }
            case "s": if mode == .video { say(player.cycle("sub")) }
            case "a": say(player.cycle("audio"))
            case "l":
                let all = EndMode.allCases, next = all[(all.firstIndex(of: player.endMode)! + 1) % all.count]
                player.setEndMode(next); say(next.message)
            case "b": player.previous(); wake()
            case "n": player.next(); wake()
            case "p": togglePlaylist()
            case "t": onKeepOnTop()
            default: return false
            }
        }
        return true
    }

    // MARK: Dropping files

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        let urls = s.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        let subtitles = !urls.isEmpty && urls.allSatisfy { MediaKind.of($0) == .subtitle }
        // Subtitles alone have nothing to go with until a video is open.
        if subtitles, mode != .video { return [] }
        dropHint.show(subtitles ? "Drop to add subtitles" : "Drop to play")
        return .copy
    }
    override func draggingExited(_ s: NSDraggingInfo?) { dropHint.show(nil) }
    override func draggingEnded(_ s: NSDraggingInfo) { dropHint.show(nil) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { openFrom(s.draggingPasteboard) }
    func openFrom(_ pb: NSPasteboard) -> Bool {
        var urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        if urls.isEmpty, let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased()) { urls = [u] }
        guard !urls.isEmpty else { return false }
        player.open(urls)
        return true
    }
}
