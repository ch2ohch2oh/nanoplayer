import AVFoundation
import AppKit
import XCTest
@testable import NanoPlayer

/// Runs the real app on real files, without sound and without showing its window.
@MainActor
final class AppTests: XCTestCase {
    private static let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nano-tests-\(UUID().uuidString)")
    private static var app: AppDelegate!
    private static var messages: [Player.Event] = []

    private var app: AppDelegate { Self.app }
    private var player: Player { app.player }
    private func file(_ name: String) -> URL { Self.dir.appendingPathComponent(name) }

    // Not async: those run on the main queue, which would hold up the player's own events.
    override func setUpWithError() throws {
        try MainActor.assumeIsolated {
            if Self.app == nil { try Self.launch() }
            Self.messages = []
        }
    }
    override func tearDownWithError() throws {
        try MainActor.assumeIsolated {
            player.setEndMode(.next)
            player.close()
            try wait("the start screen") { self.app.view.mode == .start }
        }
    }
    override class func tearDown() {
        super.tearDown()
        for k in ["endMode", "mini", "miniWidth", "musicSide", "recents", "volume"] { UserDefaults.standard.removeObject(forKey: k) }
        try? FileManager.default.removeItem(at: dir)
    }

    private static func launch() throws {
        for d in ["data", "music", "video", "broken", "shots"] {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        try tone(dir.appendingPathComponent("music/1.wav"))
        try tone(dir.appendingPathComponent("music/2.wav"))
        try film(dir.appendingPathComponent("video/film.mp4"))
        try Data("not a video".utf8).write(to: dir.appendingPathComponent("broken/1 bad.mp4"))
        try tone(dir.appendingPathComponent("broken/2 good.wav"))

        setenv("NANO_DATA", dir.appendingPathComponent("data").path, 1)
        _ = NSApplication.shared
        app = AppDelegate()
        app.setUp()
        app.player.set("ao", "null")
        let handle = app.player.onEvent
        app.player.onEvent = { messages.append($0); handle($0) }
    }

    private struct TimedOut: Error {}
    private func wait(_ what: String, line: UInt = #line, _ done: () -> Bool) throws {
        let end = Date() + 5
        while !done() {
            guard Date() < end else { XCTFail("Waited too long for \(what)", line: line); throw TimedOut() }
            RunLoop.main.run(until: Date() + 0.02)
        }
    }
    private func open(_ name: String, line: UInt = #line) throws {
        player.open([file(name)])
        try wait("\(name) to play", line: line) { self.player.path == self.file(name).path && self.player.isPlaying && self.player.time > 0 }
    }
    private func space(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                         characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
    }
    private func shot() throws -> String? {
        Self.messages = []
        player.screenshot()
        var result: String??
        try wait("the screenshot") {
            for case .screenshot(let folder) in Self.messages { result = .some(folder) }
            return result != nil
        }
        return result!
    }

    // MARK: Tests

    func testScreenshot() throws {
        try open("video/film.mp4")
        let normal = try XCTUnwrap(player.string("screenshot-directory"))
        XCTAssertEqual(normal, FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0].path)

        // Not on the real Desktop.
        defer { player.set("screenshot-directory", normal) }
        player.set("screenshot-directory", file("shots").path)
        XCTAssertEqual(try shot(), "shots")
        let saved = try FileManager.default.contentsOfDirectory(atPath: file("shots").path)
        XCTAssertEqual(saved.count, 1)
        XCTAssertFalse(saved[0].contains(":"))

        player.set("screenshot-directory", "/dev/null/nowhere")
        XCTAssertNil(try shot(), "a failed screenshot must not be reported as saved")
    }

    func testSpeedStaysInItsFolder() throws {
        try open("music/1.wav")
        player.setSpeed(1.5)
        try wait("the speed") { self.player.speed == 1.5 }
        try open("music/2.wav")
        XCTAssertEqual(player.speed, 1.5)
        try open("video/film.mp4")
        try wait("normal speed") { self.player.speed == 1 }
    }

    func testMusicWindow() throws {
        try open("music/1.wav")
        try wait("the music window") { self.app.view.mode == .audio }
        XCTAssertEqual(app.window.frame.width, app.window.frame.height)
        XCTAssertFalse(app.contextMenu().items.contains { $0.title == "Speed" })
        let side = app.window.frame.width

        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        XCTAssertTrue(app.view.mini)
        XCTAssertEqual(app.window.frame.height, 125)
        let items = app.contextMenu().items
        for title in ["Speed", "When This Ends", "Mini Player"] { XCTAssertTrue(items.contains { $0.title == title }, title) }

        // It comes back the way it was left, also after a video.
        try open("video/film.mp4")
        try wait("the video window") { self.app.view.mode == .video && self.app.window.frame.height > 200 }
        XCTAssertFalse(app.view.mini)
        try open("music/1.wav")
        try wait("the mini player") { self.app.view.mode == .audio && self.app.window.frame.height == 125 }

        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        XCTAssertFalse(app.view.mini)
        XCTAssertEqual(app.window.frame.size, NSSize(width: side, height: side))
    }

    func testMiniPlayerFromTheMenu() throws {
        try open("music/1.wav")
        try wait("the music window") { self.app.view.mode == .audio }
        let bar = app.view.bar, side = app.window.frame.width
        XCTAssertTrue(bar.resize.isHidden, "full screen is for video")
        app.view.toggle(.more)
        app.view.layoutSubtreeIfNeeded()
        try XCTUnwrap(row("Mini Player")).performClick(nil)
        app.view.layoutSubtreeIfNeeded()
        XCTAssertTrue(app.view.mini)
        XCTAssertTrue(bar.more.isHidden)
        XCTAssertGreaterThan(bar.play.frame.midY, bar.timeline.frame.midY)

        // Looping shows wherever it fits.
        for width in [400, 320] as [CGFloat] {
            app.window.setContentSize(NSSize(width: width, height: app.window.frame.height))
            player.setEndMode(.loop)
            app.view.refresh()
            app.view.layoutSubtreeIfNeeded()
            XCTAssertFalse(bar.loop.isHidden)
            XCTAssertGreaterThanOrEqual(bar.loop.frame.minX, bar.next.frame.maxX)
        }
        player.stopLooping()

        // There is no ⋯ there; the green button is one of the ways back.
        XCTAssertFalse(app.windowShouldZoom(app.window, toFrame: .zero))
        app.view.layoutSubtreeIfNeeded()
        XCTAssertFalse(app.view.mini)
        XCTAssertFalse(bar.more.isHidden)
        XCTAssertEqual(app.window.frame.width, side)

        try open("video/film.mp4")
        try wait("the video window") { self.app.view.mode == .video }
        XCTAssertFalse(bar.resize.isHidden)
        app.view.toggle(.more)
        XCTAssertNil(row("Mini Player"))
    }
    /// A row of the open pop-up.
    private func row(_ title: String) -> FlatButton? {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return all(app.view).compactMap { $0 as? FlatButton }.first { $0.look == .row && $0.title == title }
    }

    /// With everything showing at once that can: a loop, a changed speed and very long times.
    func testTheSmallestWindowsFitEverything() throws {
        let bar = app.view.bar
        func check(_ what: String, _ right: [NSView]) throws {
            player.setEndMode(.loop)
            player.setSpeed(0.75)
            try wait("the speed") { self.player.speed == 0.75 }
            app.view.refresh()
            for sliding in [false, true] {
                bar.openVolume(at: sliding ? NSPoint(x: bar.volume.frame.midX, y: bar.volume.frame.midY) : nil)
                bar.timeline.update(time: 36000, duration: 72000, buffered: 0)
                bar.needsLayout = true
                app.view.layoutSubtreeIfNeeded()
                // In music the speed makes way for the slider.
                let left = [bar.volume] + (sliding ? [bar.volumeSlider] : []) + (bar.audio ? (sliding ? [] : [bar.speedChip]) : [bar.tracks])
                let row = left + (player.queue.count > 1 ? [bar.previous, bar.play, bar.next] : [bar.play]) + right
                for v in row { XCTAssertFalse(v.isHidden, "\(what): \(v.accessibilityLabel() ?? "")") }
                for (a, b) in zip(row, row.dropFirst()) {
                    XCTAssertLessThanOrEqual(a.frame.maxX, b.frame.minX, "\(what): \(a.accessibilityLabel() ?? "") and \(b.accessibilityLabel() ?? "")")
                }
                XCTAssertGreaterThanOrEqual(row.first!.frame.minX, 0)
                XCTAssertLessThanOrEqual(row.last!.frame.maxX, bar.bounds.width)
                XCTAssertGreaterThan(bar.timeline.frame.width, 100, what)
            }
            bar.openVolume(at: nil)
            guard !bar.more.isHidden else { return }
            app.view.toggle(.more)
            app.view.layoutSubtreeIfNeeded()
            let menu = try XCTUnwrap(app.view.subviews.compactMap { $0 as? MenuPanel }.first)
            XCTAssertGreaterThanOrEqual(menu.frame.height, menu.wantedHeight, "\(what): the ⋯ menu")
            app.view.closePanels()
        }

        try open("music/1.wav")
        try wait("both songs") { self.player.queue.count == 2 && self.app.view.mode == .audio }
        let side = app.window.minSize.width
        app.window.setContentSize(NSSize(width: side, height: side))
        try check("music", [bar.loop, bar.more])
        app.toggleMini()
        app.window.setContentSize(app.window.minSize)
        try check("mini player", [bar.loop])
        app.toggleMini()

        try open("video/film.mp4")
        try wait("the video window") { self.app.view.mode == .video && self.player.queue.count == 1 }
        app.window.setContentSize(app.window.minSize)
        try check("video", [bar.speedChip, bar.loop, bar.more, bar.resize])
    }

    func testSpeedAndLoopBothShow() throws {
        try open("music/1.wav")
        try wait("the music window") { self.app.view.mode == .audio }
        let bar = app.view.bar
        player.setSpeed(1.25)
        player.setEndMode(.loop)
        try wait("the speed") { self.player.speed == 1.25 }
        for _ in 0..<2 { // the full window, then the mini player
            app.view.refresh()
            app.view.layoutSubtreeIfNeeded()
            XCTAssertFalse(bar.speedChip.isHidden)
            XCTAssertFalse(bar.loop.isHidden)
            XCTAssertLessThan(bar.speedChip.frame.maxX, bar.previous.frame.minX)
            // The volume slider opens in the same place.
            bar.openVolume(at: NSPoint(x: bar.volume.frame.midX, y: bar.volume.frame.midY))
            XCTAssertEqual(bar.speedChip.alphaValue, 0)
            bar.openVolume(at: nil)
            XCTAssertEqual(bar.speedChip.alphaValue, 1)
            app.toggleMini()
        }
        player.setSpeed(1)
        try wait("normal speed") { self.player.speed == 1 }
    }

    func testPointingAtTheMiniTimeline() throws {
        try open("music/1.wav")
        try wait("the music window") { self.app.view.mode == .audio }
        let bar = app.view.bar
        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        bar.timeline.onHover((42, 100))
        XCTAssertEqual(bar.elapsedLabel.stringValue, "0:42")
        XCTAssertEqual(bar.elapsedLabel.textColor, Theme.gold)
        bar.timeline.onHover(nil)
        XCTAssertNotEqual(bar.elapsedLabel.stringValue, "0:42")
        XCTAssertEqual(bar.elapsedLabel.textColor, .white)

        bar.timeline.onHover((42, 100))
        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        XCTAssertNotEqual(bar.elapsedLabel.stringValue, "0:42", "the full window has its bubble instead")
    }

    func testMiniPlayerMovesTheWindowButtons() throws {
        let close = try XCTUnwrap(app.window.standardWindowButton(.closeButton))
        func spot() -> NSPoint { let p = close.convert(NSPoint(x: 0, y: close.bounds.midY), to: nil); return NSPoint(x: p.x, y: app.window.frame.height - p.y) }
        try open("music/1.wav")
        try wait("the music window") { self.app.view.mode == .audio }
        let usual = spot()
        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(spot(), NSPoint(x: 18, y: 25), "level with the title")
        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(spot(), usual, "back where macOS puts them")
    }

    func testPlaylistOpensUpTheMiniPlayer() throws {
        try open("music/1.wav")
        try wait("both songs") { self.player.queue.count == 2 && self.app.view.mode == .audio }
        app.toggleMini()
        app.view.layoutSubtreeIfNeeded()
        app.view.togglePlaylist()
        XCTAssertGreaterThan(app.window.frame.height, 200)
    }

    func testStoppingALoopGoesBack() throws {
        try open("music/1.wav")
        player.setEndMode(.stop)
        player.setEndMode(.loop)
        player.stopLooping()
        XCTAssertEqual(player.endMode, .stop)
    }

    func testLoopingStaysInItsFolder() throws {
        try open("music/1.wav")
        try wait("both songs") { self.player.queue.count == 2 }
        player.setEndMode(.loop)
        player.next()
        try wait("the next song") { self.player.url?.lastPathComponent == "2.wav" && self.player.time > 0 }
        XCTAssertEqual(player.endMode, .loop)
        XCTAssertEqual(player.string("loop-file"), "inf")
        player.previous()
        try wait("the first song") { self.player.url?.lastPathComponent == "1.wav" && self.player.time > 0 }
        XCTAssertEqual(player.endMode, .loop)
        try open("video/film.mp4")
        XCTAssertEqual(player.endMode, .next)
        XCTAssertEqual(player.string("loop-file"), "no")
    }

    func testOpeningRightAfterClosing() throws {
        for i in 1...20 {
            player.close()
            player.close()
            try open("music/\(1 + i % 2).wav")
        }
    }

    func testBrokenFileStartsNothingElse() throws {
        player.open([file("broken/1 bad.mp4")])
        try wait("the error") { Self.messages.contains { if case .failed = $0 { return true }; return false } }
        RunLoop.main.run(until: Date() + 0.5)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNotEqual(player.path, file("broken/2 good.wav").path)
    }

    func testHistory() throws {
        // A finished or short song counts as history too.
        try open("music/1.wav")
        try open("music/2.wav")
        player.savePosition()
        XCTAssertEqual(Store.forStart().prefix(2).map(\.path), [file("music/2.wav").path, file("music/1.wav").path])

        // Six newer songs don't push out a half-watched film.
        let songs = try (1...6).map { i in
            let song = file("music/copy \(i).wav")
            try FileManager.default.copyItem(at: file("music/1.wav"), to: song)
            return song.path
        }
        defer { songs.forEach { try? FileManager.default.removeItem(atPath: $0) } }
        let film = file("video/film.mp4").path
        Store.recents = []
        Store.touchRecent(path: film, title: "Film", progress: 0.5, duration: 60)
        for s in songs { Store.touchRecent(path: s, title: "Song", progress: 0, duration: 60) }
        Store.touchRecent(path: file("gone.mp4").path, title: "Gone", progress: 0.5, duration: 60)
        XCTAssertEqual(Store.forStart().map(\.path), songs.reversed().prefix(4) + [film])
    }

    func testStartScreenNames() {
        XCTAssertEqual(StartView.name("Into the tribe.mp4"), "Into the tribe")
        XCTAssertEqual(StartView.name("Vol. 2"), "Vol. 2")
    }

    func testHoldingSpace() throws {
        try open("music/1.wav")
        app.view.keyDown(with: space(.keyDown))
        try wait("double speed") { self.player.speed == 2 }
        app.view.keyUp(with: space(.keyUp))
        try wait("normal speed") { self.player.speed == 1 }
        XCTAssertTrue(player.isPlaying, "letting go must not pause")
    }

    func testHoldingSpaceIntoAnotherFolder() throws {
        try open("music/1.wav")
        player.setSpeed(1.5)
        try wait("the speed") { self.player.speed == 1.5 }
        app.view.keyDown(with: space(.keyDown))
        try wait("double speed") { self.player.speed == 2 }
        try open("video/film.mp4")
        XCTAssertEqual(player.speed, 2, "Space is still held")
        app.view.keyUp(with: space(.keyUp))
        try wait("the usual speed, not the last folder's") { self.player.speed == 1 }
        XCTAssertTrue(player.isPlaying)
    }

    func testFolderWithNothingToPlay() throws {
        let folder = file("papers")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        func told() -> Bool { Self.messages.contains { if case .nothingToPlay("papers") = $0 { return true }; return false } }
        player.open([folder])
        XCTAssertTrue(told())

        // Adding it to the playlist says so too, and leaves what is playing alone.
        try open("music/1.wav")
        Self.messages = []
        player.insert([folder], at: 0)
        XCTAssertTrue(told())
        XCTAssertTrue(player.isPlaying)
    }

    // MARK: Sample files

    private static func tone(_ url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000 * 60)!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = 0.1 * sin(Float(i) * 0.3) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
    private static func film(_ url: URL) throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        var picture: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &picture)
        for second in 0..<60 {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
            frames.append(picture!, withPresentationTime: CMTime(value: Int64(second), timescale: 1))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if let error = writer.error { throw error }
    }
}
