import AppKit

private let lyricItemID = NSTouchBarItem.Identifier("dev.codex.TouchBarLyrics.lyric")

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate {
    private var statusItem: NSStatusItem!
    private var statusText: NSMenuItem!
    private var sourceText: NSMenuItem!
    private var privateItem: NSMenuItem!
    private var onlineItem: NSMenuItem!
    private var mainlandItem: NSMenuItem!
    private var playerText: NSMenuItem!
    private var playerMenuItems: [NSMenuItem] = []
    private var preferredPlayer = UserDefaults.standard.string(forKey: "preferredPlayer") ?? ""
    private var previewWindow: NSWindow!
    private var previewLabel: NSTextField!
    private var touchButton: NSButton!
    private var bar: NSTouchBar!
    private var timer: Timer?
    private var lyricTimer: Timer?
    private var lastSnapshot: MusicSnapshot?
    private var leadMenuItems: [NSMenuItem] = []
    private var leadSeconds: TimeInterval = UserDefaults.standard.object(forKey: "lyricLeadSeconds") == nil
        ? 0.5 : UserDefaults.standard.double(forKey: "lyricLeadSeconds")
    private let worker = DispatchQueue(label: "dev.codex.TouchBarLyrics.music")
    private let cacheWorker = DispatchQueue(label: "dev.codex.TouchBarLyrics.cache")
    private var inFlight = false
    private var lastKey = ""
    private var lyrics: Lyrics?
    private var lyricSource = "尚未找到同步歌詞"
    private var lastCacheScan = Date.distantPast
    private var cacheScanInFlight = false
    private var onlineInFlight = false
    private var lastOnlineScan = Date.distantPast
    private var onlineLyricsEnabled = UserDefaults.standard.object(forKey: "onlineLyricsEnabled") == nil
        ? true : UserDefaults.standard.bool(forKey: "onlineLyricsEnabled")
    private var mainlandLyricsEnabled = UserDefaults.standard.bool(forKey: "mainlandLyricsEnabled")
    private var lastAXLine: String?
    private var reportedAXKey = ""
    private var lastDisplayed = ""
    private var privateEnabled = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        makeInterface()
        Diagnostics.record("App started; accessibility=\(MusicAccessibility.isAuthorized)")
        poll()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if privateEnabled { TBLPrivateDismiss() }
    }

    private func makeInterface() {
        bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = [lyricItemID]

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "♫ 詞"
        let menu = NSMenu()
        statusText = NSMenuItem(title: "等待 Apple Music…", action: nil, keyEquivalent: "")
        statusText.isEnabled = false
        menu.addItem(statusText)
        playerText = NSMenuItem(title: "播放器：等待偵測", action: nil, keyEquivalent: "")
        playerText.isEnabled = false
        menu.addItem(playerText)
        sourceText = NSMenuItem(title: "來源：尚未找到同步歌詞", action: nil, keyEquivalent: "")
        sourceText.isEnabled = false
        menu.addItem(sourceText)
        menu.addItem(NSMenuItem(title: "顯示歌詞視窗與 Touch Bar", action: #selector(showWindow), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "選擇 LRC 資料夾…", action: #selector(chooseFolder), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "打開 LRC 資料夾", action: #selector(openFolder), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "重新搜尋同步歌詞", action: #selector(refreshLyrics), keyEquivalent: ""))
        let playerItem = NSMenuItem(title: "選擇播放器", action: nil, keyEquivalent: "")
        let playerMenu = NSMenu()
        for (title, id) in PlayerReader.choices {
            let item = NSMenuItem(title: title, action: #selector(selectPlayer), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            item.state = preferredPlayer == id ? .on : .off
            playerMenu.addItem(item)
            playerMenuItems.append(item)
        }
        playerItem.submenu = playerMenu
        menu.addItem(playerItem)
        mainlandItem = NSMenuItem(title: "使用網易雲／QQ 歌詞備援（非公開介面）",
                                  action: #selector(toggleMainlandLyrics), keyEquivalent: "")
        mainlandItem.state = mainlandLyricsEnabled ? .on : .off
        menu.addItem(mainlandItem)
        onlineItem = NSMenuItem(title: "使用 LRCLIB 網路備援（傳送歌曲資訊）",
                                action: #selector(toggleOnlineLyrics), keyEquivalent: "")
        onlineItem.state = onlineLyricsEnabled ? .on : .off
        menu.addItem(onlineItem)
        let leadItem = NSMenuItem(title: "歌詞提前顯示", action: nil, keyEquivalent: "")
        let leadMenu = NSMenu()
        for (milliseconds, title) in [(0, "不提前"), (250, "提前 0.25 秒"),
                                      (500, "提前 0.5 秒"), (750, "提前 0.75 秒"),
                                      (1000, "提前 1 秒")] {
            let item = NSMenuItem(title: title, action: #selector(setLead), keyEquivalent: "")
            item.target = self
            item.tag = milliseconds
            item.state = abs(leadSeconds - Double(milliseconds) / 1000) < 0.001 ? .on : .off
            leadMenu.addItem(item)
            leadMenuItems.append(item)
        }
        leadItem.submenu = leadMenu
        menu.addItem(leadItem)
        menu.addItem(NSMenuItem(title: "允許讀取 Music 畫面歌詞…", action: #selector(allowAccessibility), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "開啟診斷記錄", action: #selector(openDiagnostics), keyEquivalent: ""))
        privateItem = NSMenuItem(title: "實驗：跨 App 常駐顯示（私有 API）", action: #selector(togglePrivate), keyEquivalent: "")
        menu.addItem(privateItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "結束", action: #selector(quit), keyEquivalent: "q"))
        for item in menu.items where item.action != nil { item.target = self }
        statusItem.menu = menu

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 150),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "Touch Bar 歌詞"
        window.center()
        window.isReleasedWhenClosed = false
        window.touchBar = bar
        let label = NSTextField(labelWithString: "等待 Apple Music…")
        label.alignment = .center
        label.font = .systemFont(ofSize: 20)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        window.contentView?.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -20),
            label.centerYAnchor.constraint(equalTo: window.contentView!.centerYAnchor)
        ])
        previewWindow = window
        previewLabel = label
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == lyricItemID else { return nil }
        let item = NSCustomTouchBarItem(identifier: identifier)
        let button = NSButton(title: lastDisplayed.isEmpty ? "等待 Apple Music…" : lastDisplayed,
                              target: self, action: #selector(showWindow))
        button.bezelStyle = .rounded
        button.lineBreakMode = .byTruncatingTail
        button.toolTip = "點按以顯示歌詞視窗"
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 350).isActive = true
        item.view = button
        touchButton = button
        return item
    }

    private func poll() {
        guard !inFlight else { return }
        inFlight = true
        let needsAX = lyrics == nil && lastSnapshot?.bundleID == "com.apple.Music" && MusicAccessibility.isAuthorized
        let player = preferredPlayer
        worker.async { [weak self] in
            // NSAppleScript stays on this serial queue for its entire lifetime.
            let result = SharedReader.reader.read(preferred: player)
            let axLine = needsAX ? MusicAccessibility.currentLine() : nil
            DispatchQueue.main.async { [weak self] in
                self?.inFlight = false
                self?.update(result, axLine: axLine)
                self?.scheduleNext(after: self?.pollInterval(for: result) ?? 3)
            }
        }
    }

    private func scheduleNext(after seconds: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.poll() }
        timer?.tolerance = min(0.3, seconds * 0.2)
    }

    private func pollInterval(for result: Result<MusicSnapshot?, MusicReader.ReadError>) -> TimeInterval {
        switch result {
        case .failure: return 3
        case .success(nil): return 5
        case .success(let snapshot?): return snapshot.state == "playing" ? 0.75 : 2.5
        }
    }

    private func update(_ result: Result<MusicSnapshot?, MusicReader.ReadError>, axLine: String? = nil) {
        lyricTimer?.invalidate()
        lastAXLine = axLine
        switch result {
        case .failure(let error):
            lastSnapshot = nil
            if case .message(let message) = error {
                Diagnostics.record("Music read failed: \(message)")
                display(message)
            }
        case .success(nil):
            lastSnapshot = nil
            lastKey = ""
            lyrics = nil
            lastAXLine = nil
            lyricSource = "尚未找到同步歌詞"
            playerText.title = "播放器：等待偵測"
            display("尚未偵測到正在播放的音樂")
        case .success(let snapshot?):
            guard snapshot.state != "stopped", !snapshot.title.isEmpty else {
                lastSnapshot = nil
                lastKey = ""
                lyrics = nil
                lastAXLine = nil
                lyricSource = "尚未找到同步歌詞"
                display("播放器尚未播放")
                return
            }
            playerText.title = "播放器：\(PlayerReader.name(for: snapshot.bundleID))"
            let key = [snapshot.bundleID, snapshot.id, snapshot.artist, snapshot.album, snapshot.title]
                .joined(separator: "\u{1f}")
            lastSnapshot = snapshot
            if key != lastKey {
                lastKey = key
                Diagnostics.record("Track changed [\(snapshot.bundleID)]: \(snapshot.artist) — \(snapshot.title); duration=\(snapshot.duration)")
                lastAXLine = axLine
                lastCacheScan = .distantPast
                lastOnlineScan = .distantPast
                onlineInFlight = false
                lyrics = nil
                lyricSource = "尚未找到同步歌詞"
                if snapshot.bundleID != "com.apple.Music" { loadLocalLyrics(for: snapshot) }
            }
            if snapshot.bundleID == "com.apple.Music" && lyricSource != "Music 本機快取" && !cacheScanInFlight &&
                Date().timeIntervalSince(lastCacheScan) > 30 {
                scanMusicCache(for: snapshot, key: key)
            }
            if lyrics == nil && !cacheScanInFlight && (onlineLyricsEnabled || mainlandLyricsEnabled) && !onlineInFlight &&
                Date().timeIntervalSince(lastOnlineScan) > 120 {
                scanOnline(for: snapshot, key: key)
            }
            let displayPosition = LyricClock.position(
                sample: snapshot.position, sampleUptime: snapshot.sampleUptime,
                now: ProcessInfo.processInfo.systemUptime,
                playing: snapshot.state == "playing", lead: leadSeconds)
            let line = lyrics?.line(at: displayPosition)
            let fallback = "\(snapshot.artist) — \(snapshot.title)"
            if line == nil && lyrics == nil, let axLine = lastAXLine {
                lyricSource = "Music 歌詞畫面"
                if reportedAXKey != key {
                    Diagnostics.record("Accessibility current line found")
                    reportedAXKey = key
                }
                display(snapshot.state == "paused" ? "⏸ \(axLine)" : axLine)
                return
            }
            let missing = onlineLyricsEnabled || mainlandLyricsEnabled ? "未找到同步歌詞" : "未找到本機同步歌詞"
            let text = line ?? (lyrics == nil
                ? "\(cacheScanInFlight ? "搜尋 Music 歌詞" : onlineInFlight ? "搜尋網路歌詞" : missing)｜\(fallback)"
                : fallback)
            display(snapshot.state == "paused" ? "⏸ \(text)" : text)
            if lyrics != nil && snapshot.state == "playing" {
                scheduleLyricTransition(after: displayPosition)
            }
        }
    }

    private func scheduleLyricTransition(after position: TimeInterval) {
        lyricTimer?.invalidate()
        guard let next = lyrics?.nextTime(after: position) else { return }
        let interval = max(0.02, next - position + 0.015)
        lyricTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self, let snapshot = self.lastSnapshot,
                  snapshot.state == "playing", let lyrics = self.lyrics else { return }
            let projected = LyricClock.position(
                sample: snapshot.position, sampleUptime: snapshot.sampleUptime,
                now: ProcessInfo.processInfo.systemUptime,
                playing: true, lead: self.leadSeconds)
            self.display(lyrics.line(at: projected) ?? "\(snapshot.artist) — \(snapshot.title)")
            self.scheduleLyricTransition(after: projected)
        }
        lyricTimer?.tolerance = min(0.02, interval * 0.1)
    }

    private func scanMusicCache(for snapshot: MusicSnapshot, key: String) {
        cacheScanInFlight = true
        lastCacheScan = Date()
        cacheWorker.async { [weak self] in
            let found = MusicCacheLyrics.find(title: snapshot.title, duration: snapshot.duration)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                Diagnostics.record("Music cache scan: \(found?.lines.count ?? 0) timed lines")
                self.cacheScanInFlight = false
                guard self.lastKey == key else { return }
                if let found {
                    self.lyrics = found
                    self.lyricSource = "Music 本機快取"
                } else if self.lyrics == nil {
                    self.loadLocalLyrics(for: snapshot)
                    if self.lyrics == nil && (self.onlineLyricsEnabled || self.mainlandLyricsEnabled) && !self.onlineInFlight &&
                        Date().timeIntervalSince(self.lastOnlineScan) > 120 {
                        self.scanOnline(for: snapshot, key: key)
                    }
                }
                if let latest = self.lastSnapshot { self.update(.success(latest)) }
            }
        }
    }

    private func scanOnline(for snapshot: MusicSnapshot, key: String) {
        guard (onlineLyricsEnabled || mainlandLyricsEnabled), !onlineInFlight else { return }
        onlineInFlight = true
        lastOnlineScan = Date()
        if mainlandLyricsEnabled {
            let useLRCLIB = onlineLyricsEnabled
            MainlandLyrics.fetch(title: snapshot.title, artist: snapshot.artist,
                                 duration: snapshot.duration) { [weak self] found, source in
                if let found {
                    self?.finishOnline(found, source: source ?? "大陸歌詞", key: key)
                } else if useLRCLIB {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.lastKey == key else { return }
                        self.scanLRCLIB(for: snapshot, key: key)
                    }
                } else {
                    self?.finishOnline(nil, source: "", key: key)
                }
            }
        } else {
            scanLRCLIB(for: snapshot, key: key)
        }
    }

    private func scanLRCLIB(for snapshot: MusicSnapshot, key: String) {
        OnlineLyrics.fetch(title: snapshot.title, artist: snapshot.artist,
                           album: snapshot.album, duration: snapshot.duration) { [weak self] found in
            self?.finishOnline(found, source: "LRCLIB", key: key)
        }
    }

    private func finishOnline(_ found: Lyrics?, source: String, key: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            Diagnostics.record("\(source) scan: \(found?.lines.count ?? 0) timed lines")
            guard self.lastKey == key else { return }
            self.onlineInFlight = false
            if let found, self.lyricSource != "Music 本機快取", self.lyrics == nil {
                self.lyrics = found
                self.lyricSource = source
            }
            if let latest = self.lastSnapshot { self.update(.success(latest)) }
        }
    }

    private func loadLocalLyrics(for snapshot: MusicSnapshot) {
        let file = LyricFiles.find(folder: lyricFolder(), artist: snapshot.artist,
                                   title: snapshot.title, trackPath: snapshot.trackPath)
        lyrics = file.flatMap(LyricFiles.read)
        if lyrics != nil { lyricSource = "本機 LRC" }
    }

    private func display(_ text: String) {
        sourceText.title = "來源：\(lyricSource)"
        guard text != lastDisplayed else { return }
        lastDisplayed = text
        previewLabel.stringValue = text
        touchButton?.title = text
        statusText.title = text
        statusItem.button?.toolTip = text
    }

    private func lyricFolder() -> URL {
        if let stored = UserDefaults.standard.string(forKey: "lyricFolder") {
            return URL(fileURLWithPath: stored, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/TouchBarLyrics", isDirectory: true)
    }

    @objc private func showWindow() {
        previewWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: "lyricFolder")
            lastKey = ""
            poll()
        }
    }

    @objc private func openFolder() {
        let folder = lyricFolder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc private func refreshLyrics() {
        lastKey = ""
        lastCacheScan = .distantPast
        lastOnlineScan = .distantPast
        poll()
    }

    @objc private func toggleOnlineLyrics() {
        onlineLyricsEnabled.toggle()
        UserDefaults.standard.set(onlineLyricsEnabled, forKey: "onlineLyricsEnabled")
        onlineItem.state = onlineLyricsEnabled ? .on : .off
        lastKey = ""
        lastCacheScan = .distantPast
        lastOnlineScan = .distantPast
        if !onlineLyricsEnabled && lyricSource == "LRCLIB" { lyrics = nil }
        poll()
    }

    @objc private func toggleMainlandLyrics() {
        mainlandLyricsEnabled.toggle()
        UserDefaults.standard.set(mainlandLyricsEnabled, forKey: "mainlandLyricsEnabled")
        mainlandItem.state = mainlandLyricsEnabled ? .on : .off
        lastKey = ""
        lastOnlineScan = .distantPast
        poll()
    }

    @objc private func selectPlayer(_ sender: NSMenuItem) {
        preferredPlayer = sender.representedObject as? String ?? ""
        UserDefaults.standard.set(preferredPlayer, forKey: "preferredPlayer")
        for item in playerMenuItems { item.state = item === sender ? .on : .off }
        lastKey = ""
        poll()
    }

    @objc private func setLead(_ sender: NSMenuItem) {
        leadSeconds = Double(sender.tag) / 1000
        UserDefaults.standard.set(leadSeconds, forKey: "lyricLeadSeconds")
        for item in leadMenuItems { item.state = item === sender ? .on : .off }
        if let snapshot = lastSnapshot { update(.success(snapshot), axLine: lastAXLine) }
    }

    @objc private func allowAccessibility() {
        MusicAccessibility.requestAuthorization()
        if !MusicAccessibility.isAuthorized,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openDiagnostics() {
        NSWorkspace.shared.open(Diagnostics.url)
    }

    @objc private func togglePrivate() {
        if privateEnabled {
            TBLPrivateDismiss()
            privateEnabled = false
            privateItem.state = .off
        } else if TBLPrivatePresent(bar) {
            privateEnabled = true
            privateItem.state = .on
        } else {
            let alert = NSAlert()
            alert.messageText = "此系統不支援實驗顯示模式"
            alert.informativeText = "私有 Touch Bar 介面不存在或已變更。仍可使用前景視窗模式。"
            alert.runModal()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

private enum SharedReader {
    static let reader = PlayerReader()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
