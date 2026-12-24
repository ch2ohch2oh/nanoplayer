import XCTest
@testable import NanoCore

final class CoreTests: XCTestCase {
    func testTimeFormat() {
        XCTAssertEqual(TimeCode.format(0), "0:00")
        XCTAssertEqual(TimeCode.format(754.9), "12:34")
        XCTAssertEqual(TimeCode.format(3723), "1:02:03")
        XCTAssertEqual(TimeCode.format(-3), "0:00")
        XCTAssertEqual(TimeCode.format(.nan), "0:00")
    }

    func testTimeParse() {
        XCTAssertEqual(TimeCode.parse("12:30"), 750)
        XCTAssertEqual(TimeCode.parse("1:02:03"), 3723)
        for bad in ["12", "1:", ":30", "1:75", "a:10", "1:2:3:4", ""] { XCTAssertNil(TimeCode.parse(bad), bad) }
    }

    func testSpeedSteps() {
        XCTAssertEqual(Speed.next(after: 1, up: true), 1.25)
        XCTAssertEqual(Speed.next(after: 1, up: false), 0.75)
        XCTAssertEqual(Speed.next(after: 3, up: true), 3)
        XCTAssertEqual(Speed.next(after: 1.1, up: false), 1)
    }

    func testMusicWindow() {
        func size(_ w: CGFloat, _ h: CGFloat, from s: CGSize) -> [CGFloat] {
            let r = MusicWindow.size(wanted: CGSize(width: w, height: h), start: s)
            return [r.width, r.height]
        }
        let full = CGSize(width: 400, height: 400), mini = CGSize(width: 400, height: 125)
        XCTAssertEqual(size(500, 400, from: full), [500, 500]) // side edge
        XCTAssertEqual(size(400, 460, from: full), [460, 460]) // bottom edge
        XCTAssertEqual(size(460, 450, from: full), [460, 460]) // corner
        XCTAssertEqual(size(250, 400, from: full), [320, 320])
        XCTAssertEqual(size(400, 230, from: full), [320, 320])
        XCTAssertEqual(size(400, 150, from: full), [400, 125]) // short enough to become the mini player
        XCTAssertEqual(size(200, 90, from: full), [320, 125])
        XCTAssertEqual(size(520, 125, from: mini), [520, 125]) // stays mini, only wider
        XCTAssertEqual(size(400, 260, from: mini), [400, 400]) // tall enough to open up again
    }

    func testLibrary() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for f in ["Ep 10.mkv", "Ep 2.mkv", "Ep 1.mp4", "Ep 2.srt", "song.mp3"] {
            try Data().write(to: dir.appendingPathComponent(f))
        }
        let s = Library.siblings(of: dir.appendingPathComponent("Ep 2.mkv"))
        XCTAssertEqual(s.before.map(\.lastPathComponent), ["Ep 1.mp4"])
        XCTAssertEqual(s.after.map(\.lastPathComponent), ["Ep 10.mkv"])
        XCTAssertEqual(Library.expand([dir]).map(\.lastPathComponent),
                       ["Ep 1.mp4", "Ep 2.mkv", "Ep 10.mkv", "song.mp3"])
    }

    func testBelongTogether() {
        func f(_ p: String) -> URL { URL(fileURLWithPath: p) }
        XCTAssertTrue(Library.belongTogether(f("/a/1.mp4"), f("/a/2.mkv")))
        XCTAssertFalse(Library.belongTogether(f("/a/1.mp4"), f("/b/2.mp4")))
        XCTAssertFalse(Library.belongTogether(f("/a/1.mp4"), f("/a/song.mp3")))
        XCTAssertFalse(Library.belongTogether(f("/a/1.mp4"), URL(string: "https://example.com/a/2.mp4")!))
    }

    func testResume() {
        XCTAssertFalse(Resume.isWorthKeeping(time: 7, duration: 30, ended: false))
        XCTAssertTrue(Resume.isWorthKeeping(time: 12, duration: 30, ended: false))
        XCTAssertFalse(Resume.isWorthKeeping(time: 26, duration: 30, ended: false))
        XCTAssertFalse(Resume.isWorthKeeping(time: 3590, duration: 3600, ended: false))
        XCTAssertFalse(Resume.isWorthKeeping(time: 12, duration: 30, ended: true))
    }
}
