# Touch Bar 歌詞

適用於 Intel MacBook Pro Touch Bar 與 macOS 15。選單列 App 可讀取 Apple Music、QQ 音樂、網易雲音樂、酷狗、酷我、汽水音樂及 Spotify 的播放資訊，並將同步歌詞顯示在 Touch Bar。介面預設繁體中文。

## 建構與啟動

需要 Xcode Command Line Tools 或 Xcode。於本資料夾執行：

```sh
./build.sh
open build/TouchBarLyrics.app
```

可把 `build/TouchBarLyrics.app` 複製到「應用程式」資料夾。此建構使用臨時簽章，首次啟動時 macOS 可能要求在「系統設定 → 隱私權與安全性」允許開啟。發佈的 Intel 版內含 `media-control`；從原始碼建構時，可設 `TBL_MEDIA_CONTROL_ROOT=/已建構的/media-control/安裝根目錄` 來一同打包。不設定時，Apple Music 與 Spotify 仍可使用；其他播放器須另外安裝 `media-control`。

若自行編譯 `media-control`，先以 `git clone --recurse-submodules https://github.com/ungive/media-control.git` 取得原始碼，使用 CMake 設定 `-DCMAKE_INSTALL_PREFIX=/自訂/安裝根目錄`，依序建構及安裝，再把該根目錄傳入 `TBL_MEDIA_CONTROL_ROOT`。發佈版的第三方版本與授權見 [ThirdParty](ThirdParty/README.md)。

啟動後在選單列找到「♫ 詞」。點「顯示歌詞視窗與 Touch Bar」即可使用公開 AppKit 模式。「選擇播放器」預設自動偵測，也可指定播放器。Apple Music 與 Spotify 首次讀取時可能要求「自動化」權限；如已拒絕，可在「系統設定 → 隱私權與安全性 → 自動化」調整。

LRC、Music 快取、網路歌詞及播放器狀態讀取都不需要輔助使用權限。本版不會自動要求該權限；選單中仍保留手動啟用的 Music 畫面讀取實驗功能。

## 播放器讀取

Apple Music 和 Spotify 使用各自的 AppleScript，讀取歌曲資訊和精確播放秒數。QQ 音樂、網易雲音樂、酷狗、酷我及汽水音樂透過 [media-control](https://github.com/ungive/media-control) 讀取 macOS 系統「正在播放」資訊；手動選擇播放器時，可在其他 App 佔據系統播放焦點的情況下查詢指定播放器。這依賴 Apple 未公開的 MediaRemote 介面；播放器若未提供標題、時長或進度，或系統介面變動，可能無法同步。此路徑不讀取帳號、Cookie 或音訊內容。**目前未在上述大陸播放器的客戶端上逐一實測。**

## 歌詞檔

預設資料夾是 `~/Music/TouchBarLyrics/`，可在選單中變更。支援 UTF-8／UTF-16 LRC、重複時間標記及 `[offset:毫秒]`。檔名依序尋找：

1. `歌手 - 歌名.lrc`
2. `歌名.lrc`
3. 本機音樂檔同名、同資料夾的 `.lrc`

例如 `王菲 - 紅豆.lrc`：

```lrc
[00:12.50]還沒好好的感受
[00:16.20]雪花綻放的氣候
```

請只使用有權使用的歌詞檔。Apple Music 的公開腳本介面提供歌曲資訊與播放位置，**沒有公開的逐行同步歌詞介面**。Music 快取只在本機唯讀使用，不匯出其中歌詞。歌詞權利仍屬原權利人。

## Music 本機歌詞快取

Apple Music 本機快取是該播放器的第一順位。工具會嘗試從 `~/Library/Caches/com.apple.Music/` 讀取已下載的 TTML；快取資料庫只以唯讀方式開啟。快取內容沒有可靠的歌曲標題欄位，因此工具按歌曲時長比對；若多份歌詞時長相近且無法從內容確認標題，就不顯示可能錯配的歌詞。切歌後會重新尋找；若暫時找不到，每 30 秒重試一次，即使已使用 LRC 或網路備援，也會在找到快取後切回它。快取搜尋在獨立佇列執行，不阻塞播放器位置讀取。亦可點「重新搜尋同步歌詞」。

此快取格式是 Music 的私有實作，Apple 更新 Music 後可能失效；Music 畫面能顯示歌詞，也不保證本機快取中仍保留相應資料。此功能不代表 Apple 提供公開同步歌詞 API。實作參考了 [Apple Music Lyrics 專案對快取位置的研究](https://github.com/Takpap/apple-music-lyrics)，本專案程式碼獨立撰寫。

## 網路歌詞備援

「使用網易雲／QQ 歌詞備援（非公開介面）」**預設關閉**。啟用後，只有本機沒有同步歌詞時才會匿名向網易雲音樂、接著向 QQ 音樂查詢。它會傳送歌名、歌手與時長，先核對搜尋結果的歌名、歌手與時長，才讀取相應同步歌詞；不用帳號或 Cookie，也不把歌詞儲存到磁碟。這些介面不是官方對第三方開放的通用歌詞 API，可能變動；可讀取不代表歌詞已授權公開再利用。

LRCLIB 備援預設開啟；可從選單「使用 LRCLIB 網路備援（傳送歌曲資訊）」隨時關閉。當本機與已啟用的網易雲／QQ 來源都沒有對應歌詞時，工具向 [LRCLIB API](https://lrclib.net/docs) 傳送歌名、歌手、專輯和時長；先含專輯查詢，未匹配時再試不含專輯。它只接受歌名、歌手與時長吻合的同步 LRC；每首歌首次需要時才查詢，失敗後最多每兩分鐘重試。工具不把下載的歌詞儲存到磁碟。

LRCLIB 是社群資料庫；其 API 可公開讀取，**不表示每份歌詞都已取得權利人授權**。網路無法連線、沒有匹配版本或僅有靜態歌詞時，仍可能找不到同步歌詞。

## 歌詞提前顯示

對有時間標記的 LRC、Music 本機快取或網路歌詞，工具會在兩次播放器位置讀取之間估算播放時間，並在下一行的時間點安排更新。選單「歌詞提前顯示」可設為 0、0.25、0.5、0.75 或 1 秒，預設 0.5 秒。若歌詞仍慢半拍，逐級增加；若出現得太早，逐級減少。暫停時不套用提前量；拖動進度後下一次位置讀取會重新校準，通常在約 0.75 秒內。

Music 歌詞畫面只提供當前行、沒有未來行的時間標記，這個提前量無法套用於該來源。

## Music 歌詞畫面

若其他來源都沒有可用歌詞，工具可在已取得「輔助使用」權限後，嘗試讀取 Music 歌詞畫面標記的當前行。Music 的歌詞畫面須保持開啟；這條路徑不會下載、保存或匯出歌詞。**目前在這台 macOS 15 上尚未可靠辨識當前行**，因此不應依賴它。此方法參考了 [Notch Lyrics 對 Music 輔助使用結構的研究](https://github.com/Tiger0821/notch-lyrics)。

## 跨 App 顯示

Apple 公開的 `NSTouchBar` 只顯示前景 App 的 Touch Bar。選單中的「實驗：跨 App 常駐顯示（私有 API）」是使用者自行選擇的私有 API 模式；它以系統模態 Touch Bar 嘗試在切換 App 後繼續顯示，並保留關閉按鈕。可再次點選選單項目退出。這些未公開介面可能在 macOS 更新後失效，不適用於 Mac App Store；本版本並不保證每個系統狀態都持續顯示。

## 行為與限制

- 播放時約每 0.75 秒輪詢一次；暫停時約 2.5 秒，沒有播放器時約 5 秒。文字沒有變化時不重繪。切歌時重新找歌詞，暫停與 seek 後依播放器回報的播放秒數更新。
- 歌詞比對依播放器回報的歌手與歌名，特殊符號或不同版本名稱可能需要手動調整檔名。
- 同時關閉 LRCLIB 與網易雲／QQ 備援後沒有網路歌詞查詢；工具不要求任何播放器的帳號或媒體庫權限。
- 選單「開啟診斷記錄」會打開本機記錄，包含歌曲名稱、時長和來源比對結果，**不記錄歌詞文字**。

## 測試

```sh
xcrun swiftc -module-cache-path build/ModuleCache Sources/LRC.swift Tests/main.swift -o build/lrc-tests && build/lrc-tests
xcrun swiftc -module-cache-path build/ModuleCache Sources/MusicReader.swift Sources/PlayerReader.swift Tests/Player/main.swift -o build/player-tests && build/player-tests
```

發佈版內含的 `media-control` 與 `mediaremote-adapter` 採 BSD 3-Clause 授權，授權文字見 `ThirdParty/media-control-BSD-3-Clause.txt`。
