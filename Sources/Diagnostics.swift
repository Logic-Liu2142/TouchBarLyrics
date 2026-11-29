import Foundation

enum Diagnostics {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/TouchBarLyrics/diagnostic.log")

    static func record(_ message: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0) ?? 0 > 65_536 {
            try? fm.removeItem(at: url)
        }
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }
}
