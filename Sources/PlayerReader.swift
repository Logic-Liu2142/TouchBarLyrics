import AppKit

/// Reads the selected player. Apple Music and Spotify use their own scripting
/// dictionaries; other players use the optional media-control command.
final class PlayerReader {
    private let apple = MusicReader()
    private let spotify = SpotifyReader()
    private let system = MediaControlReader()
    var hasSystemReader: Bool { system.available }

    static let choices: [(String, String)] = [
        ("自動偵測", ""), ("Apple Music", "com.apple.Music"),
        ("QQ 音樂", "com.tencent.QQMusicMac"), ("網易雲音樂", "com.netease.163music"),
        ("酷狗音樂", "com.kugou.mac.Music"), ("酷我音樂", "com.wenyu.kwplayermac"),
        ("汽水音樂", "com.soda.music"), ("Spotify", "com.spotify.client")
    ]

    static func name(for bundleID: String) -> String {
        let lower = bundleID.lowercased()
        if lower == "com.apple.music" { return "Apple Music" }
        if lower.contains("qqmusic") { return "QQ 音樂" }
        if lower.contains("netease") || lower.contains("163music") { return "網易雲音樂" }
        if lower.contains("kugou") { return "酷狗音樂" }
        if lower.contains("kuwo") || lower.contains("kwplayermac") { return "酷我音樂" }
        if lower.contains("qishui") || lower.contains("soda") { return "汽水音樂" }
        if lower == "com.spotify.client" { return "Spotify" }
        return "其他播放器"
    }

    static func supports(_ bundleID: String) -> Bool { name(for: bundleID) != "其他播放器" }

    func read(preferred bundleID: String) -> Result<MusicSnapshot?, MusicReader.ReadError> {
        if bundleID == "com.apple.Music" { return apple.read() }
        if bundleID == "com.spotify.client" { return spotify.read() }
        if !bundleID.isEmpty {
            guard system.available else {
                return .failure(.message("此播放器需先安裝 media-control"))
            }
            return .success(system.read(bundleID: bundleID))
        }
        if let snapshot = system.read(bundleID: nil) {
            if snapshot.bundleID == "com.apple.Music" {
                if case .success(let exact?) = apple.read() { return .success(exact) }
            } else if snapshot.bundleID == "com.spotify.client" {
                if case .success(let exact?) = spotify.read() { return .success(exact) }
            }
            return .success(snapshot)
        }
        let music = apple.read()
        if case .success(let current?) = music, current.state == "playing" { return music }
        let other = spotify.read()
        if case .success(let current?) = other, current.state == "playing" { return other }
        if case .success(let current?) = music, current.state != "stopped" { return music }
        if case .success(let current?) = other, current.state != "stopped" { return other }
        if case .failure = music { return music }
        return other
    }
}

private final class SpotifyReader {
    private let script = NSAppleScript(source: """
        tell application id "com.spotify.client"
            set s to player state as text
            if s is "stopped" then return {s, "", "", "", "", 0, 0}
            set t to current track
            return {s, id of t as text, name of t as text, artist of t as text,
                    album of t as text, (duration of t as real) / 1000, player position as real}
        end tell
        """)

    func read() -> Result<MusicSnapshot?, MusicReader.ReadError> {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            return .success(nil)
        }
        guard let script else { return .failure(.message("無法建立 Spotify 腳本")) }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String ?? "未知錯誤"
            return .failure(.message("無法讀取 Spotify：\(message)"))
        }
        func field(_ index: Int) -> String { result.atIndex(index)?.stringValue ?? "" }
        return .success(MusicSnapshot(bundleID: "com.spotify.client", state: field(1), id: field(2),
                                      title: field(3), artist: field(4), album: field(5),
                                      duration: result.atIndex(6)?.doubleValue ?? 0,
                                      position: result.atIndex(7)?.doubleValue ?? 0,
                                      sampleUptime: ProcessInfo.processInfo.systemUptime, trackPath: nil))
    }
}

final class MediaControlReader {
    private let executable = [
        Bundle.main.resourceURL?.appendingPathComponent("MediaControl/bin/media-control").path,
        "/usr/local/bin/media-control", "/opt/homebrew/bin/media-control"
    ].compactMap { $0 }
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    var available: Bool { executable != nil }

    func read(bundleID: String?) -> MusicSnapshot? {
        guard let executable else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["get", "--now", "--no-artwork"] + (bundleID.map { ["--bundle-id=\($0)"] } ?? [])
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return nil }
        guard done.wait(timeout: .now() + 2) == .success else {
            process.terminate()
            return nil
        }
        guard process.terminationStatus == 0,
              let object = try? JSONSerialization.jsonObject(with: output.fileHandleForReading.readDataToEndOfFile()) else {
            return nil
        }
        let records = (object as? [[String: Any]]) ?? (object as? [String: Any]).map { [$0] } ?? []
        return records.compactMap(Self.snapshot).sorted { $0.state == "playing" && $1.state != "playing" }.first
    }

    static func snapshot(_ record: [String: Any]) -> MusicSnapshot? {
        let bundle = (record["parentApplicationBundleIdentifier"] as? String)
            ?? (record["bundleIdentifier"] as? String) ?? ""
        guard PlayerReader.supports(bundle),
              let title = record["title"] as? String, !title.isEmpty else { return nil }
        let duration = (record["duration"] as? NSNumber)?.doubleValue ?? 0
        let position = (record["elapsedTimeNow"] as? NSNumber)?.doubleValue
            ?? (record["elapsedTime"] as? NSNumber)?.doubleValue ?? 0
        let playing = (record["playing"] as? Bool) ?? false
        let id = (record["uniqueIdentifier"] as? String)
            ?? (record["contentItemIdentifier"] as? String) ?? ""
        return MusicSnapshot(bundleID: bundle, state: playing ? "playing" : "paused", id: id,
                             title: title, artist: record["artist"] as? String ?? "",
                             album: record["album"] as? String ?? "", duration: duration,
                             position: position, sampleUptime: ProcessInfo.processInfo.systemUptime,
                             trackPath: nil)
    }
}
