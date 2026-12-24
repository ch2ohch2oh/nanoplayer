import AppKit
import Cmpv
import NanoCore

struct Track {
    let id: Int
    let type: String
    let title: String
    let detail: String
    let selected: Bool
    let isCover: Bool
}

struct Chapter { let title: String; let time: Double }

/// What happens when the current file finishes.
enum EndMode: String, CaseIterable {
    case next, loop, stop
    var label: String {
        switch self {
        case .next: "Autoplay"
        case .loop: "Loop"
        case .stop: "Play once"
        }
    }
    var message: String {
        switch self {
        case .next: "Autoplay next file"
        case .loop: "Loop this file"
        case .stop: "Play once, then stop"
        }
    }
}

struct QueueEntry { let title: String; let path: String; let current: Bool }

/// mpv names local files by path and everything else by URL.
func mediaURL(_ name: String) -> URL? { name.hasPrefix("/") ? URL(fileURLWithPath: name) : URL(string: name) }

/// Runs `args` with a NULL-terminated C argv.
func withArgv<R>(_ args: [String], _ body: (UnsafeMutablePointer<UnsafePointer<CChar>?>) -> R) -> R {
    var argv: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) } + [nil]
    defer { argv.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
    return argv.withUnsafeMutableBufferPointer { body($0.baseAddress!) }
}

/// Owns the mpv core. All state here is a mirror of mpv's, refreshed from its events.
@MainActor
final class Player {
    enum Event { case time, state, tracks, queue, loading, loaded, resumed(Double), videoSize, closed, failed(String), screenshot(folder: String?) }

    let mpv: OpaquePointer
    var onEvent: (Event) -> Void = { _ in }

    private(set) var path: String?
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var endMode = EndMode(rawValue: UserDefaults.standard.string(forKey: "endMode") ?? "") ?? .next
    private(set) var subDelay = 0.0
    private(set) var subScale = 1.0
    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var bufferedTo = 0.0
    private(set) var paused = true
    private(set) var buffering = false
    private(set) var ended = false
    private(set) var volume = 100.0
    private(set) var muted = false
    var silent: Bool { muted || volume < 1 }
    private(set) var speed = 1.0
    private(set) var tracks: [Track] = []
    private(set) var chapters: [Chapter] = []
    private(set) var queue: [QueueEntry] = []
    private(set) var videoSize = CGSize.zero

    var hasFile: Bool { path != nil }
    var isPlaying: Bool { hasFile && !paused && !ended }
    var hasVideo: Bool { tracks.contains { $0.type == "video" && !$0.isCover } }
    var hasCover: Bool { tracks.contains { $0.type == "video" && $0.isCover } }
    var isLocal: Bool { path?.hasPrefix("/") ?? false }
    var url: URL? { path.flatMap(mediaURL) }
    var chapterIndex: Int? { chapters.lastIndex { $0.time <= time + 0.01 } }
    var chapterTitle: String? { chapterIndex.map { chapters[$0].title } }

    var index: Int { queue.firstIndex(where: \.current) ?? 0 }
    var hasNext: Bool { index < queue.count - 1 }

    private var modeBeforeLoop = EndMode.next
    private var startingName = ""
    private var pendingSubs: [URL] = []
    /// A file opened on its own; its folder neighbours are queued once it turns out to play.
    private var awaitingNeighbours: URL?
    private var awaitingFirstFrame = false
    private var seekInFlight = false
    private var seekCount = 0
    private var pendingSeek: (Double, Bool)?
    private var lastSaved = 0.0
    private var usualSpeed = 1.0
    private static let screenshotReply: UInt64 = 1

    init() {
        // Finder-launched apps get a bare PATH; yt-dlp (for web URLs) usually lives in Homebrew's.
        setenv("PATH", (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin", 1)
        mpv = mpv_create()
        let support = Store.directory
        let options = [
            "vo": "libmpv", "hwdec": "auto-safe", "idle": "yes", "keep-open": endMode == .stop ? "always" : "yes",
            "osc": "no", "osd-level": "0", "input-default-bindings": "no", "input-media-keys": "no",
            "terminal": "no", "config": "no", "sub-auto": "fuzzy", "audio-file-auto": "no",
            "audio-display": "embedded-first", "cover-art-auto": "fuzzy",
            "target-prim": "bt.709", "volume-max": "100", "gapless-audio": "weak",
            "sub-font": "Helvetica Neue", "sub-font-size": "32", "sub-outline-size": "1.2", "sub-shadow-offset": "0.6",
            // mpv's own "~~desktop" needs its config folder, which is off here. Finder shows colons as slashes, so no %P.
            "screenshot-directory": FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0].path,
            "screenshot-template": "%F %wH.%wM.%wS.%wT",
            "resume-playback": "yes", "watch-later-directory": support.appendingPathComponent("positions").path,
            "watch-later-options": "start,aid,sid,sub-delay,audio-delay",
            "volume": String(UserDefaults.standard.object(forKey: "volume") as? Double ?? 80),
        ]
        for (k, v) in options {
            let r = mpv_set_option_string(mpv, k, v)
            if r < 0 { NSLog("mpv option %@=%@: %@", k, v, String(cString: mpv_error_string(r))) }
        }
        // Power users can still tune mpv itself.
        let conf = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/nanoplayer/mpv.conf").path
        if FileManager.default.fileExists(atPath: conf) { mpv_load_config_file(mpv, conf) }
        mpv_request_log_messages(mpv, ProcessInfo.processInfo.environment["NANO_LOG"] ?? "error")
        let r = mpv_initialize(mpv)
        precondition(r >= 0, "mpv failed to start: \(String(cString: mpv_error_string(r)))")

        usualSpeed = Double(string("speed") ?? "") ?? 1

        for name in ["time-pos", "duration", "demuxer-cache-time", "volume", "speed", "sub-delay", "sub-scale"] {
            mpv_observe_property(mpv, 0, name, MPV_FORMAT_DOUBLE)
        }
        for name in ["pause", "mute", "eof-reached", "paused-for-cache"] {
            mpv_observe_property(mpv, 0, name, MPV_FORMAT_FLAG)
        }
        for name in ["track-list", "chapter-list", "playlist", "media-title", "metadata", "path"] {
            mpv_observe_property(mpv, 0, name, MPV_FORMAT_NONE)
        }
        mpv_set_wakeup_callback(mpv, { ctx in
            let me = Unmanaged<Player>.fromOpaque(ctx!).takeUnretainedValue()
            DispatchQueue.main.async { me.drain() }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    // MARK: mpv plumbing

    func command(_ args: String...) { _ = withArgv(args) { mpv_command_async(mpv, 0, $0) } }
    private func commandSync(_ args: String...) { _ = withArgv(args) { mpv_command(mpv, $0) } }

    func set(_ name: String, _ value: String) { command("set", name, value) }

    func string(_ name: String) -> String? {
        guard let p = mpv_get_property_string(mpv, name) else { return nil }
        defer { mpv_free(p) }
        return String(cString: p)
    }

    /// Node properties come back as JSON when read as strings.
    private func json<T>(_ name: String, _: T.Type) -> T? {
        string(name).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? T }
    }

    private func drain() {
        while let e = mpv_wait_event(mpv, 0)?.pointee, e.event_id != MPV_EVENT_NONE { handle(e) }
    }

    private func handle(_ e: mpv_event) {
        switch e.event_id {
        case MPV_EVENT_COMMAND_REPLY:
            if e.reply_userdata == Self.screenshotReply {
                let folder = ((string("screenshot-directory") ?? "") as NSString).lastPathComponent
                onEvent(.screenshot(folder: e.error >= 0 ? folder : nil))
            }
        case MPV_EVENT_START_FILE:
            awaitingFirstFrame = true
            startingName = ((string("path") ?? "") as NSString).lastPathComponent
            // Looping belongs to the file it was chosen for.
            stopLooping()
            seekInFlight = false
            pendingSeek = nil
            time = 0; duration = 0; bufferedTo = 0; ended = false; videoSize = .zero
            onEvent(.loading)
        case MPV_EVENT_FILE_LOADED:
            refreshTracks()
            pendingSubs.forEach { command("sub-add", $0.path, "select") }
            pendingSubs = []
            queueNeighbours()
            onEvent(.loaded)
        case MPV_EVENT_PLAYBACK_RESTART:
            if awaitingFirstFrame {
                awaitingFirstFrame = false
                let t = Double(string("time-pos") ?? "") ?? 0
                lastSaved = t
                if t > 5, isLocal { onEvent(.resumed(t)) }
            }
            seekFinished()
        case MPV_EVENT_VIDEO_RECONFIG:
            let size = CGSize(width: Double(string("dwidth") ?? "") ?? 0, height: Double(string("dheight") ?? "") ?? 0)
            if size.width > 0, size.height > 0, size != videoSize { videoSize = size; onEvent(.videoSize) }
        case MPV_EVENT_END_FILE:
            let end = e.data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
            if end.reason == MPV_END_FILE_REASON_ERROR { onEvent(.failed(startingName)) }
            if end.reason == MPV_END_FILE_REASON_EOF, let path {
                // Finished on its own: next time it starts from the beginning.
                command("delete-watch-later-config", path)
                Store.touchRecent(path: path, title: title, progress: 0, duration: duration)
            }
        case MPV_EVENT_PROPERTY_CHANGE:
            let p = e.data.assumingMemoryBound(to: mpv_event_property.self).pointee
            property(String(cString: p.name), p)
        case MPV_EVENT_LOG_MESSAGE:
            let m = e.data.assumingMemoryBound(to: mpv_event_log_message.self).pointee
            NSLog("[mpv/%@] %@", String(cString: m.prefix), String(cString: m.text).trimmingCharacters(in: .newlines))
        default: break
        }
    }

    private func property(_ name: String, _ p: mpv_event_property) {
        let double = p.format == MPV_FORMAT_DOUBLE ? p.data.assumingMemoryBound(to: Double.self).pointee : nil
        let flag = p.format == MPV_FORMAT_FLAG && p.data.assumingMemoryBound(to: Int32.self).pointee != 0
        switch name {
        case "time-pos":
            guard let double else { return }
            time = double
            if isPlaying, abs(time - lastSaved) > 20 { lastSaved = time; savePosition() }
            onEvent(.time)
        case "duration": duration = double ?? 0; onEvent(.time)
        case "demuxer-cache-time": bufferedTo = double ?? 0
        case "volume":
            volume = double ?? volume
            UserDefaults.standard.set(volume, forKey: "volume")
            onEvent(.state)
        case "speed": speed = double ?? 1; onEvent(.state)
        case "sub-delay": subDelay = double ?? 0; onEvent(.state)
        case "sub-scale": subScale = double ?? 1; onEvent(.state)
        case "pause":
            paused = flag
            if paused { savePosition() }
            onEvent(.state)
        case "mute": muted = flag; onEvent(.state)
        case "eof-reached":
            ended = flag
            if ended { savePosition() }
            onEvent(.state)
        case "paused-for-cache": buffering = flag; onEvent(.state)
        case "track-list": refreshTracks(); onEvent(.tracks)
        case "chapter-list":
            chapters = (json(name, [[String: Any]].self) ?? []).enumerated().map { i, c in
                Chapter(title: (c["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Chapter \(i + 1)",
                        time: (c["time"] as? NSNumber)?.doubleValue ?? 0)
            }
            onEvent(.tracks)
        case "playlist":
            queue = (json(name, [[String: Any]].self) ?? []).map {
                let file = $0["filename"] as? String ?? ""
                let name = (file as NSString).lastPathComponent
                let plain = MediaKind.of(URL(fileURLWithPath: name)) == nil ? name : (name as NSString).deletingPathExtension
                return QueueEntry(title: $0["title"] as? String ?? plain,
                                  path: file, current: $0["current"] as? Bool ?? false)
            }
            onEvent(.queue)
        case "path":
            path = string("path")
            // The title can arrive before the path it is compared with.
            if path == nil { onEvent(.closed) } else { refreshTitle() }
        case "media-title", "metadata": refreshTitle()
        default: break
        }
    }

    private func refreshTitle() {
        let meta = json("metadata", [String: Any].self) ?? [:]
        func tag(_ key: String) -> String? { meta.first { $0.key.lowercased() == key }?.value as? String }
        artist = tag("artist") ?? tag("album_artist") ?? ""
        album = tag("album") ?? ""
        var t = string("media-title") ?? ""
        // Without a title tag mpv reports the file name; drop the extension.
        if let url, url.isFileURL, t == url.lastPathComponent { t = url.deletingPathExtension().lastPathComponent }
        title = t
        onEvent(.state)
    }

    private func refreshTracks() {
        tracks = (json("track-list", [[String: Any]].self) ?? []).map { t in
            let lang = (t["lang"] as? String).map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 }
            let name = t["title"] as? String
            let id = (t["id"] as? NSNumber)?.intValue ?? 0
            let external = t["external"] as? Bool ?? false
            let channels = (t["demux-channel-count"] as? NSNumber)?.intValue
            let layout = channels.map { [1: "Mono", 2: "Stereo", 6: "5.1", 8: "7.1"][$0] ?? "\($0) ch" }
            let short = ["subrip": "SRT", "hdmv_pgs_subtitle": "PGS", "dvd_subtitle": "DVD", "mov_text": "Text", "webvtt": "VTT"]
            let codec = (t["codec"] as? String).map { short[$0] ?? $0.uppercased() }
            return Track(
                id: id, type: t["type"] as? String ?? "",
                title: [lang, name].compactMap { $0 }.joined(separator: " – ").nonEmpty ?? "Track \(id)",
                detail: [external ? "External" : nil, layout, codec].compactMap { $0 }.joined(separator: " · "),
                selected: t["selected"] as? Bool ?? false,
                isCover: (t["albumart"] as? Bool ?? false) || (t["image"] as? Bool ?? false))
        }
    }

    // MARK: Opening

    /// Opens media, replacing the queue. A single file also queues its neighbours in the folder.
    func open(_ input: [URL]) {
        let subs = input.filter { MediaKind.of($0) == .subtitle }
        let media = Library.expand(input.filter { MediaKind.of($0) != .subtitle })
        guard let first = media.first else {
            if hasFile { subs.forEach { command("sub-add", $0.path, "select") } }
            return
        }
        savePosition()
        // A speed chosen for one lecture suits the next one, but not whatever else is opened later.
        if !(url.map { Library.belongTogether($0, first) } ?? false) { setSpeed(usualSpeed) }
        func name(_ u: URL) -> String { u.isFileURL ? u.path : u.absoluteString }
        commandSync("loadfile", name(first), "replace")
        awaitingNeighbours = media.count == 1 && input.count == 1 && input[0] == first && first.isFileURL ? first : nil
        for u in media.dropFirst() { commandSync("loadfile", name(u), "append") }
        pendingSubs = subs
        set("pause", "no")
    }

    /// Waiting until the file has loaded means one that can't play never starts a different one instead.
    private func queueNeighbours() {
        guard let file = awaitingNeighbours, string("path") == file.path else { return }
        awaitingNeighbours = nil
        let (before, after) = Library.siblings(of: file)
        for (i, u) in before.suffix(500).enumerated() { commandSync("loadfile", u.path, "insert-at", String(i)) }
        for u in after.prefix(500) { commandSync("loadfile", u.path, "append") }
    }

    func close() { savePosition(); command("stop") }

    /// Remembers where we are, unless we've barely started or are basically done.
    func savePosition(sync: Bool = false) {
        guard let path, duration > 0 else { return }
        // Recents show progress only when there is a saved position to go back to.
        let keep = (hasVideo || duration > 600) && Resume.isWorthKeeping(time: time, duration: duration, ended: ended)
        Store.touchRecent(path: path, title: title, progress: keep ? time / duration : 0, duration: duration)
        let cmd = keep ? "write-watch-later-config" : "delete-watch-later-config"
        sync ? commandSync(cmd) : command(cmd)
    }

    // MARK: Transport

    func togglePause() {
        guard hasFile else { return }
        if ended { seek(to: 0, exact: true); set("pause", "no") } else { set("pause", paused ? "no" : "yes") }
    }

    func play() { if !isPlaying { togglePause() } }
    func pause() { set("pause", "yes") }

    /// Only one seek runs at a time; while one is busy, just the newest target is kept.
    /// That keeps scrubbing responsive instead of queueing up stale frames.
    func seek(to t: Double, exact: Bool) {
        guard hasFile, duration > 0 else { return }
        let target = min(max(0, t), max(0, duration - 0.1))
        if seekInFlight { pendingSeek = (target, exact); return }
        seekInFlight = true
        command("seek", String(target), exact ? "absolute+exact" : "absolute+keyframes")
        time = target
        ended = false
        onEvent(.time)
        // Some streams can't jump, and mpv sends no event when a seek fails. Don't wait for it forever.
        seekCount += 1
        let this = seekCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            guard seekInFlight, seekCount == this else { return }
            time = Double(string("time-pos") ?? "") ?? time
            seekFinished()
            onEvent(.time)
        }
    }

    private func seekFinished() {
        seekInFlight = false
        if let (t, exact) = pendingSeek { pendingSeek = nil; seek(to: t, exact: exact) }
    }

    func skip(_ delta: Double) { seek(to: (pendingSeek?.0 ?? time) + delta, exact: true) }

    func setVolume(_ v: Double) {
        volume = min(100, max(0, v))
        if muted { muted = false; set("mute", "no") }
        set("volume", String(volume))
        onEvent(.state)
    }

    func toggleMute() {
        // Turned all the way down, there is no earlier volume to go back to.
        if volume < 1 { setVolume(50) } else { set("mute", muted ? "no" : "yes") }
    }
    func setSpeed(_ s: Double) { set("speed", String(s)) }
    func select(_ type: String, _ id: Int?) { set(type, id.map(String.init) ?? "no") }
    /// Reports back with a `screenshot` event: the folder the file is in, or nil if it couldn't be saved.
    func screenshot() { _ = withArgv(["screenshot", "subtitles"]) { mpv_command_async(mpv, Self.screenshotReply, $0) } }
    func step(back: Bool) { command(back ? "frame-back-step" : "frame-step") }
    func next() { if hasNext { savePosition(); command("playlist-next"); set("pause", "no") } }
    func previous() {
        if time > 5 || queue.first?.current != false { seek(to: 0, exact: true) } else { savePosition(); command("playlist-prev"); set("pause", "no") }
    }
    func playQueue(at i: Int) { savePosition(); command("playlist-play-index", String(i)); set("pause", "no") }

    func setEndMode(_ mode: EndMode) {
        if mode == .loop, endMode != .loop { modeBeforeLoop = endMode }
        endMode = mode
        set("loop-file", mode == .loop ? "inf" : "no")
        if mode != .loop {
            set("keep-open", mode == .stop ? "always" : "yes")
            UserDefaults.standard.set(mode.rawValue, forKey: "endMode")
        }
        onEvent(.state)
    }

    /// Goes back to whatever was chosen before looping.
    func stopLooping() { if endMode == .loop { setEndMode(modeBeforeLoop) } }

    func setSubDelay(_ d: Double) { set("sub-delay", String(format: "%.1f", d)) }
    func setSubScale(_ s: Double) { set("sub-scale", String(format: "%.1f", min(2, max(0.5, s)))) }

    // MARK: Playlist editing

    func insert(_ urls: [URL], at i: Int) {
        let media = Library.expand(urls.filter { MediaKind.of($0) != .subtitle })
        for (n, u) in media.enumerated() {
            command("loadfile", u.isFileURL ? u.path : u.absoluteString, "insert-at", String(i + n))
        }
    }
    func remove(at i: Int) { if queue.count > 1 { command("playlist-remove", String(i)) } }
    /// `to` is the gap the row lands in, counted before it is taken out (mpv's own convention).
    func move(_ from: Int, to: Int) { command("playlist-move", String(from), String(to)) }

    /// Switches to the next track of a kind and returns its name.
    func cycle(_ kind: String) -> String {
        let list = tracks.filter { $0.type == kind }
        let prop = kind == "sub" ? "sid" : "aid"
        guard !list.isEmpty else { return kind == "sub" ? "No subtitles" : "No audio tracks" }
        let next: Int
        if let i = list.firstIndex(where: \.selected) { next = i + 1 } else { next = 0 }
        if next == list.count, kind == "sub" { select(prop, nil); return "Subtitles off" }
        let t = list[next % list.count]
        select(prop, t.id)
        return t.title
    }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }

/// Small on-disk state: recents, and the folder where mpv keeps resume positions.
enum Store {
    struct Recent: Codable { let path: String; let title: String; let progress: Double; var duration: Double? }

    static let directory: URL = {
        // The tests keep theirs somewhere else.
        let d = ProcessInfo.processInfo.environment["NANO_DATA"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NanoPlayer")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static var recents: [Recent] {
        get {
            UserDefaults.standard.data(forKey: "recents").flatMap { try? JSONDecoder().decode([Recent].self, from: $0) } ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "recents") }
    }

    static func touchRecent(path: String, title: String, progress: Double, duration: Double) {
        recents = Array(([Recent(path: path, title: title, progress: progress, duration: duration)] + recents.filter { $0.path != path }).prefix(100))
    }

    /// What the start screen lists, newest first. Up to three unfinished files always have a place,
    /// so playing an album doesn't push out a half-watched film.
    static func forStart(_ count: Int = 5) -> [Recent] {
        let all = recents.filter { FileManager.default.fileExists(atPath: $0.path) }
        let unfinished = all.filter { $0.progress > 0 }.prefix(3).map(\.path)
        let others = all.map(\.path).filter { !unfinished.contains($0) }.prefix(count - unfinished.count)
        return all.filter { unfinished.contains($0.path) || others.contains($0.path) }
    }
}
