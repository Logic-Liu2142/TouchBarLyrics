import Foundation

let sample = """
[ar:Artist]
[offset:500]
[00:01.20][00:03.200]第一句
[00:05.00]第二句
"""
let lyrics = Lyrics(sample)
assert(lyrics.lines.count == 3)
assert(lyrics.line(at: 1.69) == nil)
assert(lyrics.line(at: 1.70) == "第一句")
assert(lyrics.line(at: 3.70) == "第一句")
assert(lyrics.line(at: 5.50) == "第二句")
assert(lyrics.nextTime(after: 1.70) == 3.70)
assert(lyrics.nextTime(after: 5.50) == nil)
assert(LyricClock.position(sample: 10, sampleUptime: 100, now: 100.3,
                           playing: true, lead: 0.5) > 10.79)
assert(LyricClock.position(sample: 10, sampleUptime: 100, now: 101,
                           playing: false, lead: 0.5) == 10)
assert(LyricFiles.safe("A/B:C") == "A_B_C")
print("LRC tests passed")
