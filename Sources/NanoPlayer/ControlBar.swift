import AppKit
import NanoCore

/// The scrubber: chapters as gaps in the line, a handle on hover, live seeking on drag.
final class TimelineView: NSView {
    var duration = 0.0, time = 0.0, buffered = 0.0
    var chapters: [Chapter] = []
    var onScrub: (Double, _ done: Bool) -> Void = { _, _ in }
    /// Time under the pointer and its x position, or nil when the pointer leaves.
    var onHover: ((Double, CGFloat)?) -> Void = { _ in }
    private var hovering = false, dragging = false
    private var drawn: (CGFloat, CGFloat) = (-1, -1)

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Position")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { TimeCode.format(time) }
    override func accessibilityPerformIncrement() -> Bool { onScrub(time + 5, true); return true }
    override func accessibilityPerformDecrement() -> Bool { onScrub(time - 5, true); return true }

    /// Redraws only when the line would actually look different.
    func update(time: Double, duration: Double, buffered: Double) {
        if !dragging { self.time = time }
        let changed = duration != self.duration
        self.duration = duration
        self.buffered = buffered
        let now = (x(self.time), x(buffered))
        if changed || abs(now.0 - drawn.0) >= 0.5 || abs(now.1 - drawn.1) >= 1 { needsDisplay = true }
    }

    private func x(_ t: Double) -> CGFloat { duration > 0 ? CGFloat(min(1, max(0, t / duration))) * bounds.width : 0 }
    private func time(at e: NSEvent) -> Double {
        let px = convert(e.locationInWindow, from: nil).x
        return Double(min(1, max(0, px / max(1, bounds.width)))) * duration
    }

    override func draw(_ dirty: NSRect) {
        drawn = (x(time), x(buffered))
        let h: CGFloat = hovering || dragging ? 6 : 4, y = bounds.midY - h / 2
        var starts = chapters.map(\.time).filter { $0 > 0 && $0 < duration }
        starts.insert(0, at: 0)
        for (i, t) in starts.enumerated() {
            let last = i == starts.count - 1
            let a = x(t) + (i == 0 ? 0 : 1.5), b = last ? bounds.width : x(starts[i + 1]) - 1.5
            guard b > a else { continue }
            let seg = NSRect(x: a, y: y, width: b - a, height: h)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: seg, xRadius: h / 2, yRadius: h / 2).addClip()
            NSColor.white.withAlphaComponent(0.36).setFill(); seg.fill()
            if drawn.1 > a { NSColor.white.withAlphaComponent(0.2).setFill(); NSRect(x: a, y: y, width: min(b, drawn.1) - a, height: h).fill(using: .sourceOver) }
            if drawn.0 > a { Theme.gold.setFill(); NSRect(x: a, y: y, width: min(b, drawn.0) - a, height: h).fill() }
            NSGraphicsContext.restoreGraphicsState()
        }
        if hovering || dragging {
            Theme.gold.setFill()
            let cx = min(bounds.width - 7, max(7, drawn.0))
            NSBezierPath(ovalIn: NSRect(x: cx - 7, y: bounds.midY - 7, width: 14, height: 14)).fill()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    private func report(_ e: NSEvent) {
        guard duration > 0 else { return }
        let t = time(at: e)
        onHover((t, x(t)))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true; needsDisplay = true; report(e) }
    override func mouseMoved(with e: NSEvent) { report(e); nextResponder?.mouseMoved(with: e) }
    override func mouseExited(with e: NSEvent) { hovering = false; needsDisplay = true; if !dragging { onHover(nil) } }
    override func mouseDown(with e: NSEvent) { guard duration > 0 else { return }; dragging = true; scrub(e, done: false) }
    override func mouseDragged(with e: NSEvent) { if dragging { scrub(e, done: false); report(e) } }
    override func mouseUp(with e: NSEvent) {
        guard dragging else { return }
        scrub(e, done: true)
        dragging = false
        if !hovering { onHover(nil) }
    }
    private func scrub(_ e: NSEvent, done: Bool) { time = time(at: e); needsDisplay = true; onScrub(time, done) }
}

/// Slides out beside the speaker button while the pointer is there.
final class VolumeSlider: NSView {
    var value = 0.0 { didSet { if value != oldValue { needsDisplay = true } } }
    var isOpen = false
    private(set) var dragging = false
    var onChange: (Double) -> Void = { _ in }
    var onRelease: () -> Void = {}

    init() {
        super.init(frame: .zero)
        alphaValue = 0
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Volume")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { "\(Int(value.rounded()))%" }
    override func accessibilityPerformIncrement() -> Bool { onChange(value + 5); return true }
    override func accessibilityPerformDecrement() -> Bool { onChange(value - 5); return true }
    override func hitTest(_ p: NSPoint) -> NSView? { isOpen ? super.hitTest(p) : nil }

    /// Where the handle's center can go.
    private var track: NSRect { NSRect(x: 8, y: bounds.midY - 2, width: bounds.width - 16, height: 4) }

    override func draw(_ dirty: NSRect) {
        let x = track.minX + track.width * value / 100
        NSColor.white.withAlphaComponent(0.36).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        Theme.gold.setFill()
        NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: x - track.minX, height: 4), xRadius: 2, yRadius: 2).fill()
        NSBezierPath(ovalIn: NSRect(x: x - 6, y: bounds.midY - 6, width: 12, height: 12)).fill()
    }

    override func mouseDown(with e: NSEvent) { dragging = true; follow(e) }
    override func mouseDragged(with e: NSEvent) { follow(e) }
    override func mouseUp(with e: NSEvent) { dragging = false; onRelease() }
    private func follow(_ e: NSEvent) {
        let x = convert(e.locationInWindow, from: nil).x
        value = min(1, max(0, (x - track.minX) / track.width)) * 100
        onChange(value)
    }
}

/// Time row above, buttons below: sound on the left, playback in the middle, the rest on the right.
/// The mini player has the buttons above, so its weight is in the middle, and leaves out ⋯.
final class ControlBar: NSView, NSTextFieldDelegate {
    let timeline = TimelineView()
    let previous = FlatButton(.icon, symbol: "backward.end.fill", size: 15, help: "Previous (B)")
    let play = FlatButton(.icon, symbol: "play.fill", size: 25, help: "Play (Space)")
    let next = FlatButton(.icon, symbol: "forward.end.fill", size: 15, help: "Next (N)")
    let volume = FlatButton(.icon, symbol: "speaker.wave.2", size: 14, help: "Mute (M)")
    let volumeSlider = VolumeSlider()
    let tracks = FlatButton(.icon, symbol: Icon.captions, size: 14, help: "Subtitles and audio")
    let more = FlatButton(.icon, symbol: "ellipsis", size: 15, help: "More")
    /// Full screen for a video, the mini player for music.
    let resize = FlatButton(.icon, symbol: "arrow.up.left.and.arrow.down.right", size: 14, help: "Full screen (F)")
    let speedChip = FlatButton(.chip, "1×", help: "Back to normal speed")
    let loop = FlatButton(.icon, symbol: Icon.loop, size: 15, help: "Stop looping")
    let titleLabel = label("", 15, .semibold), artistLabel = label("", 13, .regular, NSColor(white: 0.86, alpha: 1))
    private let elapsed = FlatButton(.icon, help: "Go to time"), remaining = FlatButton(.icon, help: "Switch between remaining and total time")
    let elapsedLabel = label("0:00")
    private let remainingLabel = label("0:00")
    private let timeField = NSTextField()
    private var showTotal = false
    private var shownTime = ""
    /// The time under the pointer. The mini player shows it in place of the current time, as a bubble would cover the buttons.
    var pointed: Double? { didSet { if pointed != oldValue { refreshTimes() } } }

    var onGoTo: (Double) -> Void = { _ in }
    var onMessage: (String) -> Void = { _ in }
    var onEditingEnded: () -> Void = {}
    var audio = false { didSet { if audio != oldValue { describeResize() } } }
    private var normalSpeed = true, looping = false
    var showsInfo = false
    /// Everything grows in full screen, where people sit further back.
    var scale: CGFloat = 1 { didSet { if scale != oldValue { applyScale() } } }
    /// The mini player's own arrangement, with smaller playback buttons.
    var slim = false { didSet { if slim != oldValue { applyScale(); describeResize() } } }
    var fullScreen = false { didSet { if fullScreen != oldValue { describeResize() } } }
    /// The arrows point the way the window will go.
    private func describeResize() {
        let shrinks = audio ? !slim : fullScreen
        resize.symbol = shrinks ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        resize.describe(audio ? (slim ? "Full window (⇧⌘M)" : "Mini player (⇧⌘M)") : fullScreen ? "Exit full screen (F)" : "Full screen (F)")
    }
    var isEditingTime: Bool { !timeField.isHidden }
    /// When the event that ended editing happened. A click elsewhere ends it before that click is delivered.
    private var editingEndedAt: TimeInterval?
    func endedEditing(with e: NSEvent) -> Bool { editingEndedAt == e.timestamp }
    var height: CGFloat { slim ? 90 : controlsHeight + (showsInfo ? 48 : 0) }
    /// The buttons and the timeline, without the song title above them.
    var controlsHeight: CGFloat { 82 * scale }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        remainingLabel.alignment = .right
        volume.widestSymbol = "speaker.wave.2"
        timeField.isHidden = true
        timeField.delegate = self
        timeField.alignment = .left
        timeField.font = Theme.font(13)
        timeField.setAccessibilityLabel("Go to time")
        elapsed.onClick = { [weak self] in self?.editTime() }
        volumeSlider.onRelease = { [weak self] in self?.syncHover() }
        remaining.onClick = { [weak self] in self?.showTotal.toggle(); self?.shownTime = ""; self?.refreshTimes() }
        for v in [titleLabel, artistLabel, timeline, elapsed, remaining, elapsedLabel, remainingLabel, timeField, volume, tracks, speedChip, volumeSlider,
                  previous, play, next, loop, more, resize] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with e: NSEvent) {}

    private func applyScale() {
        let sizes: [(FlatButton, CGFloat)] = [(previous, slim ? 13 : 15), (play, slim ? 20 : 25), (next, slim ? 13 : 15), (volume, 14), (tracks, 14), (loop, 15), (more, 15), (resize, 14)]
        for (b, s) in sizes { b.symbolSize = s * scale; b.needsDisplay = true }
        for l in [elapsedLabel, remainingLabel] { l.font = Theme.font(13 * scale) }
        timeField.font = Theme.font(13 * scale)
        needsLayout = true
    }

    func update(_ p: Player) {
        let playing = p.isPlaying
        play.symbol = playing ? "pause.fill" : "play.fill"
        play.describe(playing ? "Pause (Space)" : "Play (Space)")
        let many = p.queue.count > 1
        previous.isHidden = !many
        next.isHidden = !many
        next.isEnabled = p.hasNext
        volume.symbol = p.silent ? "speaker.slash" : p.volume < 50 ? "speaker.wave.1" : "speaker.wave.2"
        volume.describe(p.silent ? "Unmute (M)" : "Mute (M)")
        if !volumeSlider.dragging { volumeSlider.value = p.silent ? 0 : p.volume }
        tracks.isHidden = audio
        more.isHidden = slim
        normalSpeed = abs(p.speed - 1) < 0.001
        speedChip.title = Speed.label(p.speed)
        looping = p.endMode == .loop
        titleLabel.stringValue = p.title
        artistLabel.stringValue = p.artist
        timeline.chapters = p.chapters
        timeline.needsDisplay = true
        needsLayout = true
    }

    func tick(_ p: Player) {
        timeline.update(time: p.time, duration: p.duration, buffered: p.isLocal ? 0 : p.bufferedTo)
        refreshTimes()
    }

    private func refreshTimes() {
        let t = timeline.time, d = timeline.duration
        let text = TimeCode.format(pointed ?? t), key = text + (pointed == nil ? "/" : "·\(TimeCode.format(t))/") + TimeCode.format(d)
        guard key != shownTime else { return }
        // A different length can need more or less room.
        if !shownTime.hasSuffix("/" + TimeCode.format(d)) { needsLayout = true }
        shownTime = key
        elapsedLabel.stringValue = text
        elapsedLabel.textColor = pointed == nil ? .white : Theme.gold
        remainingLabel.stringValue = showTotal ? TimeCode.format(d) : "-" + TimeCode.format(d - t)
    }

    override func layout() {
        super.layout()
        let k = scale, side: CGFloat = 16, w = bounds.width
        let rowH = 44 * k, timeH = 26 * k, rowY = slim ? 41 : 8 * k, timeY = slim ? 13 : rowY + rowH
        // Times start and end on the same edges as the icons below them, and take only the room
        // this file's longest time needs. Both sides match, so the line stays centered on Play.
        let edge = 17.5 + 8 * (k - 1)
        let longest = "-" + TimeCode.format(timeline.duration) as NSString
        let tw = ceil(longest.size(withAttributes: [.font: Theme.font(13 * k)]).width) + 5
        let lh = ceil(elapsedLabel.intrinsicContentSize.height), ly = timeY + (timeH - lh) / 2
        elapsed.frame = NSRect(x: edge - 7, y: timeY - 3, width: tw + 12, height: 32 * k)
        elapsedLabel.frame = NSRect(x: edge, y: ly, width: tw, height: lh)
        timeField.frame = NSRect(x: edge - 7, y: timeY, width: tw + 14, height: 24 * k)
        remaining.frame = NSRect(x: w - edge - tw - 5, y: timeY - 3, width: tw + 12, height: 32 * k)
        remainingLabel.frame = NSRect(x: w - edge - tw, y: ly, width: tw, height: lh)
        let lineX = edge + tw + 10 * k
        timeline.frame = NSRect(x: lineX, y: timeY, width: max(20, w - 2 * lineX), height: timeH)

        let small = 32 * k, sy = rowY + (rowH - small) / 2
        play.frame = NSRect(x: w / 2 - 24 * k, y: rowY, width: 48 * k, height: rowH)
        previous.frame = NSRect(x: play.frame.minX - 40 * k, y: rowY + 2 * k, width: 40 * k, height: 40 * k)
        next.frame = NSRect(x: play.frame.maxX, y: rowY + 2 * k, width: 40 * k, height: 40 * k)
        func wide(_ b: FlatButton) -> CGFloat {
            ceil((b.title as NSString).size(withAttributes: [.font: Theme.font(12 * k, .medium)]).width) + 16 * k
        }
        var x = side - 6
        volume.frame = NSRect(x: x, y: sy, width: small, height: small)
        x += small
        // Shorter in a narrow window, so it never slides under the playback buttons.
        let slider = max(40, min(76 * k, (previous.isHidden ? play : previous).frame.minX - x))
        volumeSlider.frame = NSRect(x: x, y: sy, width: slider, height: small)
        x += (volumeSlider.isOpen ? slider : 0) + 6
        if !tracks.isHidden { tracks.frame = NSRect(x: x, y: sy, width: small, height: small) }
        // What the ⋯ menu changed shows beside it.
        x = w - side + 6
        let playbackEnd = (next.isHidden ? play : next).frame.maxX
        // In the narrowest window there may be no room to show looping.
        loop.isHidden = !looping || x - (more.isHidden ? 1 : 2) * (small + 6) - small < playbackEnd
        for b in [resize, more, loop] where !b.isHidden { x -= small; b.frame = NSRect(x: x, y: sy, width: small, height: small); x -= 6 }
        let chip = wide(speedChip)
        // Music has more on the right, so there the speed goes beside the speaker, and makes way for the volume slider.
        speedChip.frame = NSRect(x: audio ? volume.frame.maxX + 2 : x - chip, y: sy, width: chip, height: small)
        speedChip.alphaValue = audio && volumeSlider.isOpen ? 0 : 1
        // Hidden only if the words themselves would touch the playback buttons.
        let words = speedChip.frame.insetBy(dx: 8 * k, dy: 0)
        speedChip.isHidden = normalSpeed || (audio ? words.maxX > (previous.isHidden ? play : previous).frame.minX : words.minX < playbackEnd)

        titleLabel.isHidden = !showsInfo
        artistLabel.isHidden = !showsInfo
        titleLabel.frame = NSRect(x: side + 4, y: timeY + timeH + 24, width: w - 2 * side - 8, height: 20)
        artistLabel.frame = NSRect(x: side + 4, y: timeY + timeH + 5, width: w - 2 * side - 8, height: 17)
    }

    func syncHover() {
        for case let b as FlatButton in subviews { b.syncHover() }
        if let window { openVolume(at: window.isKeyWindow ? convert(window.mouseLocationOutsideOfEventStream, from: nil) : nil) }
    }

    /// Opens the slider when the pointer reaches the speaker, and closes it once the pointer leaves both.
    func openVolume(at pointer: NSPoint?) {
        let zone = volumeSlider.isOpen ? volume.frame.union(volumeSlider.frame).insetBy(dx: -4, dy: -4) : volume.frame
        let open = volumeSlider.dragging || pointer.map(zone.contains) ?? false
        guard open != volumeSlider.isOpen else { return }
        volumeSlider.isOpen = open
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.15
            c.allowsImplicitAnimation = true
            volumeSlider.animator().alphaValue = open ? 1 : 0
            needsLayout = true
            layoutSubtreeIfNeeded()
        }
    }

    // MARK: Typing an exact time

    private func editTime() {
        timeField.stringValue = elapsedLabel.stringValue
        timeField.isHidden = false
        elapsedLabel.isHidden = true
        window?.makeFirstResponder(timeField)
        timeField.currentEditor()?.selectAll(nil)
    }
    private func endEditing() {
        guard isEditingTime else { return }
        editingEndedAt = NSApp.currentEvent?.timestamp
        timeField.isHidden = true
        elapsedLabel.isHidden = false
        onEditingEnded()
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { endEditing(); return true }
        guard sel == #selector(NSResponder.insertNewline(_:)) else { return false }
        if let t = TimeCode.parse(timeField.stringValue) { onGoTo(t); endEditing() } else { onMessage("Type a time like 42:10") }
        return true
    }
    func controlTextDidEndEditing(_ n: Notification) { endEditing() }
}
