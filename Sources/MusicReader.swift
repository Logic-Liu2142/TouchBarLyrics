import AppKit

struct MusicSnapshot {
    let bundleID: String
    let state: String
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let position: TimeInterval
    let sampleUptime: TimeInterval
    let trackPath: String?
}

final class MusicReader {
    private let script: NSAppleScript?

    init() {
        script = NSAppleScript(source: """
            tell application id "com.apple.Music"
                set s to player state as text
                if s is "stopped" then return {s, "", "", "", "", 0, 0, ""}
                set t to current track
                set p to ""
                try
                    set p to POSIX path of (location of t)
                end try
                set trackID to ""
                try
                    set trackID to persistent ID of t as text
                end try
                return {s, trackID, name of t as text, artist of t as text, album of t as text, duration of t as real, player position as real, p}
            end tell
            """)
        var error: NSDictionary?
        _ = script?.compileAndReturnError(&error)
    }

    enum ReadError: Error { case message(String) }

    func read() -> Result<MusicSnapshot?, ReadError> {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            return .success(nil)
        }
        guard let script else { return .failure(.message("無法建立 Music 腳本")) }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if error != nil {
            let message = error?[NSAppleScript.errorMessage] as? String ?? "未知錯誤"
            return .failure(.message("無法讀取 Music：\(message)"))
        }
        func field(_ index: Int) -> String { result.atIndex(index)?.stringValue ?? "" }
        return .success(MusicSnapshot(bundleID: "com.apple.Music", state: field(1), id: field(2), title: field(3),
                                      artist: field(4), album: field(5),
                                      duration: result.atIndex(6)?.doubleValue ?? 0,
                                      position: result.atIndex(7)?.doubleValue ?? 0,
                                      sampleUptime: ProcessInfo.processInfo.systemUptime,
                                      trackPath: field(8).isEmpty ? nil : field(8)))
    }
}
