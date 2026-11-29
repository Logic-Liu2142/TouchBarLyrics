import Foundation

/// Anonymous, undocumented endpoints. Never called unless the user enables the
/// separate menu option. No cookies, account data, or downloaded lyrics are stored.
enum MainlandLyrics {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func fetch(title: String, artist: String, duration: TimeInterval,
                      completion: @escaping (Lyrics?, String?) -> Void) {
        guard !title.isEmpty, !artist.isEmpty, duration > 0 else {
            completion(nil, nil)
            return
        }
        fetchNetEase(title: title, artist: artist, duration: duration) { lyrics in
            if let lyrics {
                completion(lyrics, "網易雲音樂")
            } else {
                fetchQQ(title: title, artist: artist, duration: duration) { lyrics in
                    completion(lyrics, lyrics == nil ? nil : "QQ 音樂")
                }
            }
        }
    }

    static func fetchNetEase(title: String, artist: String, duration: TimeInterval,
                             completion: @escaping (Lyrics?) -> Void) {
        let search = url("https://music.163.com/api/search/get", [
            "s": "\(title) \(artist)", "type": "1", "limit": "8", "offset": "0"
        ])
        request(search, referer: "https://music.163.com/") { json in
            let songs = (json?["result"] as? [String: Any])?["songs"] as? [[String: Any]] ?? []
            let candidates: [(Int, Double)] = songs.compactMap { song in
                guard let id = song["id"] as? Int,
                      let name = song["name"] as? String, matches(name, title),
                      let artists = song["artists"] as? [[String: Any]],
                      artists.contains(where: { matches($0["name"] as? String ?? "", artist) }),
                      let milliseconds = song["duration"] as? Double else { return nil }
                let delta = abs(milliseconds / 1000 - duration)
                return delta <= 2.5 ? (id, delta) : nil
            }
            guard let id = candidates.min(by: { $0.1 < $1.1 })?.0 else {
                completion(nil)
                return
            }
            let lyricURL = url("https://music.163.com/api/song/lyric", [
                "id": String(id), "lv": "-1", "kv": "-1", "tv": "-1"
            ])
            request(lyricURL, referer: "https://music.163.com/") { json in
                let source = (json?["lrc"] as? [String: Any])?["lyric"] as? String ?? ""
                let lyrics = Lyrics(source)
                completion(lyrics.lines.isEmpty ? nil : lyrics)
            }
        }
    }

    static func fetchQQ(title: String, artist: String, duration: TimeInterval,
                        completion: @escaping (Lyrics?) -> Void) {
        let search = url("https://c.y.qq.com/soso/fcgi-bin/client_search_cp", [
            "w": "\(title) \(artist)", "p": "1", "n": "8", "format": "json", "new_json": "1"
        ])
        request(search, referer: "https://y.qq.com/") { json in
            let songs = ((json?["data"] as? [String: Any])?["song"] as? [String: Any])?["list"]
                as? [[String: Any]] ?? []
            let candidates: [(String, Double)] = songs.compactMap { song in
                guard let mid = song["mid"] as? String,
                      let name = song["name"] as? String, matches(name, title),
                      let singers = song["singer"] as? [[String: Any]],
                      singers.contains(where: { matches($0["name"] as? String ?? "", artist) }),
                      let seconds = song["interval"] as? Double else { return nil }
                let delta = abs(seconds - duration)
                return delta <= 3 ? (mid, delta) : nil
            }
            guard let mid = candidates.min(by: { $0.1 < $1.1 })?.0 else {
                completion(nil)
                return
            }
            let lyricURL = url("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg", [
                "songmid": mid, "format": "json", "nobase64": "1"
            ])
            request(lyricURL, referer: "https://y.qq.com/") { json in
                let lyrics = Lyrics(json?["lyric"] as? String ?? "")
                completion(lyrics.lines.isEmpty ? nil : lyrics)
            }
        }
    }

    private static func url(_ base: String, _ query: [String: String]) -> URL {
        var parts = URLComponents(string: base)!
        parts.queryItems = query.sorted(by: { $0.key < $1.key })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url!
    }

    private static func request(_ url: URL, referer: String,
                                completion: @escaping ([String: Any]?) -> Void) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 7
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("TouchBarLyrics/0.6.0", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let data, data.count < 2_000_000,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(nil)
                return
            }
            completion(json)
        }.resume()
    }

    private static func matches(_ candidate: String, _ wanted: String) -> Bool {
        func normalize(_ text: String) -> String {
            let simplified = text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
            let folded = simplified.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                                            locale: Locale(identifier: "en_US_POSIX"))
            return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        }
        let a = normalize(candidate), b = normalize(wanted)
        return !a.isEmpty && !b.isEmpty && a == b
    }
}
