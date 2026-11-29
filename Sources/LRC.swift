import Foundation

struct LyricLine: Equatable {
    let time: TimeInterval
    let text: String
}

struct Lyrics {
    let lines: [LyricLine]

    init(lines: [LyricLine]) { self.lines = lines.sorted { $0.time < $1.time } }

    init(_ source: String) {
        let timestamp = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)
        var parsed: [LyricLine] = []
        var offset: TimeInterval = 0
        for raw in source.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.lowercased().hasPrefix("[offset:") {
                let value = line.dropFirst(8).split(separator: "]").first.flatMap { Double($0) }
                if let value { offset = value / 1000 }
                continue
            }
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = timestamp.matches(in: line, range: range)
            guard let last = matches.last,
                  let end = Range(last.range, in: line) else { continue }
            let content = line[end.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !content.isEmpty else { continue }
            for match in matches {
                func part(_ index: Int) -> String? {
                    guard let range = Range(match.range(at: index), in: line) else { return nil }
                    return String(line[range])
                }
                guard let minutes = Double(part(1) ?? ""),
                      let seconds = Double(part(2) ?? "") else { continue }
                let fraction = part(3) ?? ""
                let decimal = Double(fraction).map { $0 / pow(10, Double(fraction.count)) } ?? 0
                parsed.append(LyricLine(time: max(0, minutes * 60 + seconds + decimal + offset), text: content))
            }
        }
        lines = parsed.sorted { $0.time < $1.time }
    }

    func line(at position: TimeInterval) -> String? {
        guard !lines.isEmpty else { return nil }
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? lines[low - 1].text : nil
    }

    func nextTime(after position: TimeInterval) -> TimeInterval? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position { low = mid + 1 } else { high = mid }
        }
        return low < lines.count ? lines[low].time : nil
    }
}

enum LyricClock {
    static func position(sample: TimeInterval, sampleUptime: TimeInterval,
                         now: TimeInterval, playing: Bool, lead: TimeInterval) -> TimeInterval {
        max(0, sample + (playing ? max(0, now - sampleUptime) + max(0, lead) : 0))
    }
}

enum LyricFiles {
    static func safe(_ value: String) -> String {
        value.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func find(folder: URL, artist: String, title: String, trackPath: String?) -> URL? {
        let fm = FileManager.default
        let names = ["\(safe(artist)) - \(safe(title)).lrc", "\(safe(title)).lrc"]
        let candidates = names.map { folder.appendingPathComponent($0) } +
            (trackPath.map { [URL(fileURLWithPath: $0).deletingPathExtension().appendingPathExtension("lrc")] } ?? [])
        return candidates.first { fm.isReadableFile(atPath: $0.path) }
    }

    static func read(_ url: URL) -> Lyrics? {
        let encodings: [String.Encoding] = [.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian]
        for encoding in encodings {
            if let text = try? String(contentsOf: url, encoding: encoding) {
                return Lyrics(text)
            }
        }
        return nil
    }
}
