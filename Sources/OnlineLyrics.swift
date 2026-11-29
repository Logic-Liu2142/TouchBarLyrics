import Foundation

/// Optional, read-only LRCLIB lookup. Sends song metadata only when enabled.
enum OnlineLyrics {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private struct Response: Decodable {
        let trackName: String
        let artistName: String
        let duration: Double
        let syncedLyrics: String?
        let instrumental: Bool
    }

    static func fetch(title: String, artist: String, album: String,
                      duration: TimeInterval, completion: @escaping (Lyrics?) -> Void) {
        guard duration > 0, !title.isEmpty, !artist.isEmpty else {
            completion(nil)
            return
        }
        request(title: title, artist: artist, album: album.isEmpty ? nil : album,
                duration: duration) { result in
            if result == nil && !album.isEmpty {
                request(title: title, artist: artist, album: nil,
                        duration: duration, completion: completion)
            } else {
                completion(result)
            }
        }
    }

    private static func request(title: String, artist: String, album: String?,
                                duration: TimeInterval, completion: @escaping (Lyrics?) -> Void) {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "duration", value: String(Int(duration.rounded())))
        ]
        if let album { components.queryItems?.append(URLQueryItem(name: "album_name", value: album)) }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("TouchBarLyrics/0.6.0 (personal macOS application)", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let data,
                  let record = try? JSONDecoder().decode(Response.self, from: data),
                  !record.instrumental,
                  abs(record.duration - duration) <= 2,
                  matches(record.trackName, title),
                  matches(record.artistName, artist),
                  let source = record.syncedLyrics else {
                completion(nil)
                return
            }
            let lyrics = Lyrics(source)
            completion(lyrics.lines.isEmpty ? nil : lyrics)
        }.resume()
    }

    private static func matches(_ candidate: String, _ wanted: String) -> Bool {
        func normalized(_ text: String) -> String {
            let simplified = text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
            let folded = simplified.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                                            locale: Locale(identifier: "en_US_POSIX"))
            return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        }
        let a = normalized(candidate), b = normalized(wanted)
        return !a.isEmpty && !b.isEmpty && (a == b || (min(a.count, b.count) >= 4 && (a.contains(b) || b.contains(a))))
    }
}
