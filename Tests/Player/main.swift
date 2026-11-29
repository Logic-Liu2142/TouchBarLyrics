import Foundation

let qq = MediaControlReader.snapshot([
    "bundleIdentifier": "com.tencent.QQMusicMac",
    "title": "海阔天空", "artist": "Beyond", "album": "樂與怒",
    "duration": 326.0, "elapsedTimeNow": 42.25, "playing": true
])
assert(qq?.bundleID == "com.tencent.QQMusicMac")
assert(qq?.state == "playing")
assert(qq?.position == 42.25)
assert(PlayerReader.name(for: "com.wenyu.kwplayermac") == "酷我音樂")
assert(MediaControlReader.snapshot([
    "bundleIdentifier": "com.apple.Safari", "title": "Video", "playing": true
]) == nil)
print("Player metadata tests passed")
