import AppKit
import MediaPlayer
import NanoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    let player = Player()
    private(set) var view: PlayerView!
    private(set) var window: NSWindow!
    private var awake: NSObjectProtocol?
    private let recentMenu = NSMenu(title: "Open Recent")
    private var rightClickMenu: NSMenu?
    private var frameAfterFullScreen = false

    func applicationDidFinishLaunching(_ n: Notification) {
        setUp()
        makeMenus()
        remoteCommands()
        window.makeKeyAndOrderFront(nil)
        view.focus()
        NSApp.activate(ignoringOtherApps: true)
    }
    /// Everything but showing itself, which is all the tests need.
    func setUp() {
        makeWindow()
        player.onEvent = { [weak self] in self?.handle($0) }
    }
    func application(_ a: NSApplication, open urls: [URL]) {
        // Finder can deliver files before launch has finished.
        DispatchQueue.main.async { self.player.open(urls) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { player.savePosition(sync: true) }

    // MARK: Window

    private func makeWindow() {
        view = PlayerView(player: player)
        window = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "NanoPlayer"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = .fullScreenPrimary
        window.minSize = NSSize(width: 520, height: 292)
        window.contentView = view
        window.delegate = self
        window.center()
        view.onOpenPanel = { [weak self] in self?.openFile() }
        view.onFullScreen = { [weak self] in
            guard let self, self.view.mode == .video || self.view.isFullScreen else { return }
            self.window.toggleFullScreen(nil)
        }
        view.contextMenu = { [weak self] in self?.contextMenu() }
        view.onMini = { [weak self] in self?.toggleMini() }
        view.onKeepOnTop = { [weak self] in
            guard let self else { return }
            let on = self.window.level != .floating
            self.window.level = on ? .floating : .normal
            self.view.say(on ? "Staying on top" : "Normal window")
        }
    }
    func windowDidResize(_ n: Notification) { view.placeWindowButtons() }
    func windowDidResignKey(_ n: Notification) { view.endSpace(toggle: false) }
    func windowDidEnterFullScreen(_ n: Notification) { view.needsLayout = true; view.wake() }
    func windowDidExitFullScreen(_ n: Notification) {
        view.needsLayout = true
        view.wake()
        if frameAfterFullScreen { frameAfterFullScreen = false; sizeWindow() }
    }

    // MARK: Music window size

    private var dragStart = NSSize.zero
    func windowWillStartLiveResize(_ n: Notification) { dragStart = window.frame.size }
    func windowWillResize(_ w: NSWindow, to wanted: NSSize) -> NSSize {
        guard view.mode == .audio, window.inLiveResize else { return wanted }
        return fitting(MusicWindow.size(wanted: wanted, start: dragStart))
    }
    func windowDidEndLiveResize(_ n: Notification) { rememberMusicSize() }
    /// The green button switches between the two shapes; music has no use for full screen.
    func windowShouldZoom(_ w: NSWindow, toFrame f: NSRect) -> Bool {
        guard view.mode == .audio else { return true }
        toggleMini()
        return false
    }

    private func fitting(_ s: NSSize) -> NSSize {
        guard !MusicWindow.isMini(height: s.height) else { return s }
        let side = min(s.width, room.width, room.height)
        return NSSize(width: side, height: side)
    }
    private func musicSize(mini: Bool) -> NSSize {
        let d = UserDefaults.standard
        let width = max(MusicWindow.smallest, d.object(forKey: mini ? "miniWidth" : "musicSide") as? Double ?? 400)
        return mini ? NSSize(width: width, height: MusicWindow.miniHeight) : fitting(NSSize(width: width, height: width))
    }
    private func rememberMusicSize() {
        guard view.mode == .audio else { return }
        let mini = MusicWindow.isMini(height: window.frame.height)
        UserDefaults.standard.set(mini, forKey: "mini")
        UserDefaults.standard.set(Double(window.frame.width), forKey: mini ? "miniWidth" : "musicSide")
    }
    @objc func toggleMini() {
        guard view.mode == .audio else { return }
        let old = window.frame, size = musicSize(mini: !view.mini)
        // The top left corner stays put, unless that would push the window off the screen.
        move(to: NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height))
        rememberMusicSize()
    }

    /// The space windows can use. With no display connected there is no screen to ask, so assume a small one.
    private var room: NSRect { (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800) }

    private func move(to frame: NSRect) {
        let screen = room
        var f = frame
        f.origin.x = max(screen.minX, min(f.minX, screen.maxX - f.width))
        f.origin.y = max(screen.minY, min(f.minY, screen.maxY - f.height))
        window.setFrame(f, display: true, animate: window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func sizeWindow() {
        guard !view.isFullScreen else { frameAfterFullScreen = true; return }
        let screen = room
        var size: NSSize
        window.resizeIncrements = NSSize(width: 1, height: 1)
        window.collectionBehavior = view.mode == .audio ? .fullScreenNone : .fullScreenPrimary
        switch view.mode {
        case .start: size = NSSize(width: 720, height: 480)
        case .audio: size = musicSize(mini: UserDefaults.standard.bool(forKey: "mini"))
        case .video:
            let v = player.videoSize
            guard v.width > 0 else { return }
            let k = min(1, screen.width * 0.8 / v.width, screen.height * 0.8 / v.height)
            size = NSSize(width: (v.width * k).rounded(), height: (v.height * k).rounded())
            if size.width < 640 { // Small videos start large enough to use; tall ones get side margins.
                let up = min(640 / size.width, screen.height * 0.8 / size.height)
                size = NSSize(width: (size.width * up).rounded(), height: (size.height * up).rounded())
            }
            if size.width >= 520, size.height >= 292 { window.contentAspectRatio = size }
            size = NSSize(width: max(520, size.width), height: max(292, size.height))
        }
        window.minSize = view.mode == .audio ? NSSize(width: MusicWindow.smallest, height: MusicWindow.miniHeight) : NSSize(width: 520, height: 292)
        let old = window.frame
        move(to: NSRect(x: old.midX - size.width / 2, y: old.midY - size.height / 2, width: size.width, height: size.height))
        view.focus()
    }

    // MARK: Player events

    private var sizedFor = CGSize.zero
    private func handle(_ e: Player.Event) {
        switch e {
        case .time: view.tick(); return
        case .loading: break
        case .loaded:
            let was = view.mode
            view.setMode(player.hasVideo ? .video : .audio)
            if view.mode == .audio, was != .audio { sizedFor = .zero; sizeWindow() }
            if view.mode == .audio, view.isFullScreen { window.toggleFullScreen(nil) }
        case .videoSize:
            // Episodes of the same shape keep whatever window size you chose.
            if view.mode == .video, player.videoSize != sizedFor { sizedFor = player.videoSize; sizeWindow() }
        case .tracks:
            // Between two files the track list is empty for a moment; that says nothing about the kind of file.
            if player.hasFile, !player.tracks.isEmpty, view.mode != .start, (view.mode == .video) != player.hasVideo { view.setMode(player.hasVideo ? .video : .audio); sizeWindow() }
        case .resumed(let t):
            view.say("Resumed at \(TimeCode.format(t))", button: "Start over", seconds: 6) { [weak self] in self?.player.seek(to: 0, exact: true) }
        case .failed(let name): view.say("Can’t play \(name)", seconds: 4)
        case .nothingToPlay(let name): view.say("Nothing to play in “\(name)”", seconds: 4)
        case .screenshot(let folder): view.say(folder.map { "Screenshot saved to \($0)" } ?? "Couldn’t save the screenshot", seconds: folder == nil ? 4 : 1.3)
        case .closed:
            // The path is briefly empty between two files too.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                guard !player.hasFile, view.mode != .start else { return }
                if view.isFullScreen { window.toggleFullScreen(nil) }
                view.setMode(.start)
                sizedFor = .zero
                sizeWindow()
                window.title = "NanoPlayer"
            }
        case .state, .queue: break
        }
        view.refresh()
        if player.hasFile, !player.title.isEmpty { window.title = player.title }
        let video = player.isPlaying && player.hasVideo
        if video, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Playing video")
        } else if !video, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
        nowPlaying()
    }

    // MARK: Media keys and Control Center

    private func nowPlaying() {
        let c = MPNowPlayingInfoCenter.default()
        guard player.hasFile else { c.nowPlayingInfo = nil; c.playbackState = .stopped; return }
        c.nowPlayingInfo = [MPMediaItemPropertyTitle: player.title, MPMediaItemPropertyArtist: player.artist,
                            MPMediaItemPropertyPlaybackDuration: player.duration,
                            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.time,
                            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? player.speed : 0]
        c.playbackState = player.isPlaying ? .playing : .paused
    }
    private func remoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ cmd: MPRemoteCommand, _ f: @escaping (Player) -> Void) {
            cmd.addTarget { [weak self] _ in
                DispatchQueue.main.async { if let p = self?.player { f(p) } }
                return .success
            }
        }
        on(c.togglePlayPauseCommand) { $0.togglePause() }
        on(c.playCommand) { $0.play() }
        on(c.pauseCommand) { $0.pause() }
        on(c.nextTrackCommand) { $0.next() }
        on(c.previousTrackCommand) { $0.previous() }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            let t = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
            DispatchQueue.main.async { self?.player.seek(to: t, exact: true) }
            return .success
        }
    }

    // MARK: Menu bar

    @objc private func openFile() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        if p.runModal() == .OK { player.open(p.urls) }
    }
    @objc private func paste(_ s: Any?) { if !view.openFrom(.general) { view.say("Copy a link or a file first") } }
    @objc private func openRecent(_ i: NSMenuItem) { player.open([URL(fileURLWithPath: i.representedObject as! String)]) }
    @objc private func clearRecent() { Store.recents = []; if view.mode == .start { view.setMode(.start) } }
    @objc private func key(_ i: NSMenuItem) { view.perform(key: i.representedObject as! String) }
    @objc private func tracks() { view.toggle(.tracks) }
    @objc private func closeFile() { player.close() }
    @objc private func showInFinder() { if player.isLocal, let u = player.url { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
    @objc private func setSpeed(_ i: NSMenuItem) { player.setSpeed(i.representedObject as! Double) }
    @objc private func setEnd(_ i: NSMenuItem) { player.setEndMode(EndMode(rawValue: i.representedObject as! String)!) }
    @objc private func addSubs() { view.addSubtitles() }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        let k = i.representedObject as? String
        if i.action == #selector(key) {
            if k == "t" { i.state = window.level == .floating ? .on : .off; return true }
            if k == "n" { return player.hasNext }
            if k == "p" { return player.queue.count > 1 }
            if ["f", "s", "S"].contains(k) { return view.mode == .video }
            return player.hasFile
        }
        if i.action == #selector(tracks) || i.action == #selector(addSubs) { return view.mode == .video }
        if i.action == #selector(toggleMini) { i.state = view.mini ? .on : .off; return view.mode == .audio }
        if i.action == #selector(closeFile) { return player.hasFile }
        return true
    }

    func menuWillOpen(_ m: NSMenu) {
        if m === rightClickMenu { view.contextMenuOpen = true }
        // Single-key shortcuts are only displayed here. The window handles the keys itself,
        // so typing in a text field never triggers them.
        for i in m.items where i.action == #selector(key) { i.keyEquivalent = i.representedObject as! String; i.keyEquivalentModifierMask = i.keyEquivalent == "S" ? .shift : [] }
    }
    func menuDidClose(_ m: NSMenu) {
        if m === rightClickMenu { view.contextMenuOpen = false }
        for i in m.items where i.action == #selector(key) { i.keyEquivalent = "" }
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        guard m === recentMenu else { return }
        m.removeAllItems()
        for r in Store.recents.prefix(10) where r.path.hasPrefix("/") {
            let i = NSMenuItem(title: r.title, action: #selector(openRecent), keyEquivalent: "")
            i.representedObject = r.path
            i.target = self
            m.addItem(i)
        }
        if !m.items.isEmpty { m.addItem(.separator()) }
        m.addItem(withTitle: "Clear Menu", action: #selector(clearRecent), keyEquivalent: "").target = self
    }

    private func item(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
        i.keyEquivalentModifierMask = mods
        i.target = target
        return i
    }
    /// An item for one of the window's single-key commands.
    private func k(_ t: String, _ key: String) -> NSMenuItem {
        let i = item(t, #selector(self.key(_:)), target: self)
        i.representedObject = key
        return i
    }

    /// Only what applies right now, so it stays short.
    func contextMenu() -> NSMenu {
        let m = NSMenu(), line = NSMenuItem.separator
        m.delegate = self
        let video = view.mode == .video
        if view.mode == .start {
            m.addItem(item("Open File…", #selector(openFile), "o", target: self))
        } else {
            m.addItem(k(player.isPlaying ? "Pause" : "Play", " "))
            if player.queue.count > 1 { [k("Previous File", "b"), k("Next File", "n"), k("Playlist", "p")].forEach(m.addItem) }
            m.addItem(line())
            if video { [item("Subtitles and Audio", #selector(tracks), target: self), k("Take Screenshot", "S"), k("Full Screen", "f")].forEach(m.addItem) }
            if view.mini {
                // The only way to reach these there, as the pop-up doesn't fit.
                func choices(_ title: String, _ items: [NSMenuItem]) {
                    let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    top.submenu = NSMenu()
                    items.forEach(top.submenu!.addItem)
                    m.addItem(top)
                }
                func choice(_ t: String, _ a: Selector, _ value: Any, on: Bool) -> NSMenuItem {
                    let i = item(t, a, target: self)
                    i.representedObject = value
                    i.state = on ? .on : .off
                    return i
                }
                choices("Speed", [0.75, 1, 1.25, 1.5, 2].map { choice(Speed.label($0), #selector(setSpeed), $0, on: abs(player.speed - $0) < 0.001) })
                choices("When This Ends", EndMode.allCases.map { choice($0.label, #selector(setEnd), $0.rawValue, on: player.endMode == $0) })
            }
            if view.mode == .audio { m.addItem(item("Mini Player", #selector(toggleMini), "m", [.command, .shift], target: self)) }
        }
        m.addItem(k("Keep on Top", "t"))
        if view.mode != .start {
            m.addItem(line())
            if player.isLocal { m.addItem(item("Show in Finder", #selector(showInFinder), target: self)) }
            m.addItem(item("Close File", #selector(closeFile), "w", [.command, .shift], target: self))
        }
        rightClickMenu = m
        return m
    }

    private func makeMenus() {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let m = NSMenu(title: title), top = NSMenuItem()
            m.delegate = self
            items.forEach(m.addItem)
            top.submenu = m
            main.addItem(top)
            if title == "Window" { NSApp.windowsMenu = m }
        }
        func arrow(_ c: Int) -> String { String(UnicodeScalar(c)!) }
        let line = NSMenuItem.separator
        menu("NanoPlayer", [item("About NanoPlayer", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), line(),
                            item("Hide NanoPlayer", #selector(NSApplication.hide(_:)), "h"),
                            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), line(),
                            item("Quit NanoPlayer", #selector(NSApplication.terminate(_:)), "q")])
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = recentMenu
        recentMenu.delegate = self
        menu("File", [item("Open File…", #selector(openFile), "o", target: self), recent, line(),
                      k("Take Screenshot", "S"), line(), item("Close File", #selector(closeFile), "w", [.command, .shift], target: self),
                      item("Close Window", #selector(NSWindow.performClose(_:)), "w")])
        menu("Edit", [item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                      item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
        menu("Playback", [k("Play or Pause", " "), k("Back 5 Seconds", arrow(NSLeftArrowFunctionKey)), k("Forward 5 Seconds", arrow(NSRightArrowFunctionKey)),
                          k("Previous Frame", ","), k("Next Frame", "."), line(), k("Previous File", "b"), k("Next File", "n"), k("Playlist", "p"), line(),
                          k("Slower", "["), k("Faster", "]"), k("Autoplay, Loop or Play Once", "l"), line(),
                          k("Volume Up", arrow(NSUpArrowFunctionKey)), k("Volume Down", arrow(NSDownArrowFunctionKey)), k("Mute", "m")])
        menu("Tracks", [item("Subtitles and Audio", #selector(tracks), target: self), item("Add Subtitle File…", #selector(addSubs), target: self), line(),
                        k("Next Subtitles", "s"), k("Next Audio Track", "a")])
        menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Mini Player", #selector(toggleMini), "m", [.command, .shift], target: self),
                        k("Full Screen", "f"), k("Keep on Top", "t")])
        NSApp.mainMenu = main
    }
}
