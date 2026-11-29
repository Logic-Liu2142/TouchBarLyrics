import Foundation
import SQLite3

/// Reads Music's existing on-disk cache. This is an undocumented format and
/// deliberately never writes to the database, requests lyrics, or exports text.
enum MusicCacheLyrics {
    private struct Candidate {
        let lyrics: Lyrics
        let duration: TimeInterval
        let titleAppears: Bool
    }

    static func find(title: String, duration: TimeInterval) -> Lyrics? {
        guard duration > 0 else { return nil }
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/com.apple.Music", isDirectory: true)
        let database = root.appendingPathComponent("Cache.db")
        var db: OpaquePointer?
        guard sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db else { return nil }
        defer { sqlite3_close(db) }

        let sql = """
            SELECT d.isDataOnFS, d.receiver_data
            FROM cfurl_cache_response r
            JOIN cfurl_cache_receiver_data d USING(entry_ID)
            WHERE r.request_key LIKE '%ttmlLyrics%'
            ORDER BY r.time_stamp DESC LIMIT 400
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }

        var matches: [Candidate] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let bytes = sqlite3_column_blob(statement, 1) else { continue }
            let count = Int(sqlite3_column_bytes(statement, 1))
            guard count > 0 && count < 2_000_000 else { continue }
            let payload = Data(bytes: bytes, count: count)
            let data: Data
            if sqlite3_column_int(statement, 0) == 1 {
                guard let name = String(data: payload, encoding: .utf8),
                      name.range(of: #"^[A-Fa-f0-9-]{36}$"#, options: .regularExpression) != nil,
                      let contents = try? Data(contentsOf: root.appendingPathComponent("fsCachedData/\(name)")),
                      contents.count < 2_000_000 else { continue }
                data = contents
            } else {
                data = payload
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ttml = object["ttml"] as? String,
                  let parsed = TTMLLines(ttml),
                  abs(parsed.duration - duration) <= 0.35,
                  !parsed.lyrics.lines.isEmpty else { continue }
            let titleAppears = normalized(parsed.lyrics.lines.map(\.text).joined()).contains(normalized(title))
            matches.append(Candidate(lyrics: parsed.lyrics, duration: parsed.duration,
                                     titleAppears: titleAppears))
        }
        // The response has no trustworthy title field. Prefer a title appearing
        // in the text; otherwise use an exceptionally close, clearly distinct
        // duration match (Music reports duration to millisecond precision).
        let titled = matches.filter(\.titleAppears)
        let pool = (titled.isEmpty ? matches : titled)
            .sorted { abs($0.duration - duration) < abs($1.duration - duration) }
        guard let winner = pool.first else { return nil }
        let delta = abs(winner.duration - duration)
        if let second = pool.dropFirst().first {
            let nextDelta = abs(second.duration - duration)
            guard nextDelta - delta > 0.1 else { return nil }
        }
        guard winner.titleAppears || delta <= 0.05 else { return nil }
        return winner.lyrics
    }

    private static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                                  locale: Locale(identifier: "zh_TW"))
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}

private final class TTMLLines: NSObject, XMLParserDelegate {
    var lyrics: Lyrics { Lyrics(lines: collected) }
    var duration: TimeInterval { bodyDuration }
    private var inBody = false
    private var inLine = false
    private var lineStart: TimeInterval?
    private var lineText = ""
    private var collected: [LyricLine] = []
    private var bodyDuration: TimeInterval = 0

    init?(_ source: String) {
        guard let data = source.data(using: .utf8) else { return nil }
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), bodyDuration > 0 else { return nil }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        let local = name.split(separator: ":").last.map(String.init) ?? name
        if local == "body" {
            inBody = true
            bodyDuration = Self.seconds(attributes["dur"]) ?? 0
        } else if inBody && local == "p" {
            inLine = true
            lineStart = Self.seconds(attributes["begin"])
            lineText = ""
        } else if inLine && local == "span", lineStart == nil {
            lineStart = Self.seconds(attributes["begin"])
        } else if inLine && local == "br" {
            lineText += " "
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inLine { lineText += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                qualifiedName: String?) {
        let local = name.split(separator: ":").last.map(String.init) ?? name
        if local == "p" && inLine {
            let text = lineText.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let start = lineStart, !text.isEmpty { collected.append(LyricLine(time: start, text: text)) }
            inLine = false
        } else if local == "body" { inBody = false }
    }

    private static func seconds(_ raw: String?) -> TimeInterval? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("ms"), let value = Double(text.dropLast(2)) { return value / 1000 }
        if text.hasSuffix("s"), let value = Double(text.dropLast()) { return value }
        let fields = text.split(separator: ":")
        guard !fields.isEmpty && fields.count <= 3 else { return nil }
        let numbers = fields.compactMap { Double($0) }
        guard numbers.count == fields.count else { return nil }
        return numbers.reversed().enumerated().reduce(0) { $0 + $1.element * pow(60, Double($1.offset)) }
    }
}
