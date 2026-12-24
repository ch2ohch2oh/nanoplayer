import Foundation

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
