import Foundation

public enum TimeCode {
    public static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(max(0, seconds))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Parses "1:02:03" or "12:30". A bare number is not a time code.
    public static func parse(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0
        for (i, part) in parts.enumerated() {
            guard !part.isEmpty, part.count <= 4, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let n = Int(part), i == 0 || n < 60 else { return nil }
            total = total * 60 + n
        }
        return Double(total)
    }
}

public enum Fuzzy {
    /// Case-insensitive subsequence match; nil if `query` doesn't match. Higher is better.
    /// Each space-separated word must match, in any order.
    public static func score(_ query: String, _ text: String) -> Int? {
        let hay = Array(fold(text))
        var total = 0
        for word in fold(query).split(separator: " ") {
            guard let s = scoreWord(Array(word), hay) else { return nil }
            total += s
        }
        return total
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func scoreWord(_ needle: [Character], _ hay: [Character]) -> Int? {
        func boundary(_ i: Int) -> Bool { i == 0 || !(hay[i - 1].isLetter || hay[i - 1].isNumber) }
        // A contiguous run always beats scattered letters.
        if hay.count >= needle.count {
            var best: Int?
            for i in 0...(hay.count - needle.count) where hay[i..<(i + needle.count)].elementsEqual(needle) {
                best = max(best ?? 0, 1000 + (boundary(i) ? 500 : 0) - min(i, 200))
            }
            if let best { return best }
        }
        var n = 0, score = 0, last = -1
        for (i, c) in hay.enumerated() where n < needle.count && c == needle[n] {
            score += boundary(i) ? 20 : (last == i - 1 ? 10 : 0)
            if last >= 0 { score -= min(i - last - 1, 10) }
            last = i
            n += 1
        }
        return n == needle.count ? score : nil
    }
}

public enum MediaKind {
    case video, audio, subtitle

    static let videoExt: Set<String> = [
        "mkv", "mp4", "m4v", "mov", "avi", "webm", "wmv", "flv", "ts", "m2ts", "mts", "mpg", "mpeg",
        "vob", "ogv", "3gp", "rmvb", "rm", "asf", "divx", "f4v", "mxf",
    ]
    static let audioExt: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "flac", "wav", "aiff", "aif", "ogg", "oga", "opus", "wma", "alac",
        "ape", "wv", "mka", "dsf", "dff", "ac3", "dts", "tta", "caf",
    ]
    static let subtitleExt: Set<String> = ["srt", "ass", "ssa", "vtt", "sub", "sup", "idx"]

    public static var playableExtensions: [String] { (videoExt.union(audioExt)).sorted() }
    public static var subtitleExtensions: [String] { subtitleExt.sorted() }

    public static func of(_ url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if videoExt.contains(ext) { return .video }
        if audioExt.contains(ext) { return .audio }
        if subtitleExt.contains(ext) { return .subtitle }
        return nil
    }
}

public enum Library {
    static func inOrder(_ urls: [URL]) -> [URL] {
        urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Files of the same kind beside `url`, in Finder name order, split around it.
    public static func siblings(of url: URL) -> (before: [URL], after: [URL]) {
        guard url.isFileURL, let kind = MediaKind.of(url),
              let files = try? FileManager.default.contentsOfDirectory(
                at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        else { return ([], []) }
        let same = inOrder(files.filter { MediaKind.of($0) == kind })
        guard let i = same.firstIndex(where: { $0.lastPathComponent == url.lastPathComponent }) else { return ([], []) }
        return (Array(same[..<i]), Array(same[(i + 1)...]))
    }

    /// Expands folders (recursively) into the playable files inside them.
    public static func expand(_ urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isDir: ObjCBool = false
            guard url.isFileURL, FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  isDir.boolValue else { return [url] }
            let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            let files = (walker?.compactMap { $0 as? URL } ?? []).filter {
                let k = MediaKind.of($0); return k == .video || k == .audio
            }
            return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
    }
}

public enum Speed {
    public static let steps: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    public static func next(after s: Double, up: Bool) -> Double {
        up ? (steps.first { $0 > s + 0.001 } ?? steps.last!) : (steps.last { $0 < s - 0.001 } ?? steps.first!)
    }

    public static func label(_ s: Double) -> String { String(format: "%g×", s) }
}
