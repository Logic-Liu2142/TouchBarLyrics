#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p build/TouchBarLyrics.app/Contents/MacOS build/TouchBarLyrics.app/Contents/Resources
rm -rf build/TouchBarLyrics.app/Contents/Resources/MediaControl
export CLANG_MODULE_CACHE_PATH="$PWD/build/ModuleCache"
cp Resources/Info.plist build/TouchBarLyrics.app/Contents/Info.plist
if [[ -n "${TBL_MEDIA_CONTROL_ROOT:-}" ]]; then
  if [[ ! -x "$TBL_MEDIA_CONTROL_ROOT/bin/media-control" || ! -d "$TBL_MEDIA_CONTROL_ROOT/Frameworks/MediaRemoteAdapter.framework" ]]; then
    echo "TBL_MEDIA_CONTROL_ROOT is missing media-control files" >&2
    exit 1
  fi
  ditto "$TBL_MEDIA_CONTROL_ROOT" build/TouchBarLyrics.app/Contents/Resources/MediaControl
  cp ThirdParty/media-control-BSD-3-Clause.txt build/TouchBarLyrics.app/Contents/Resources/MediaControl/LICENSE.txt
fi
xcrun clang -fobjc-arc -O2 -c Sources/PrivateTouchBar.m -o build/PrivateTouchBar.o
xcrun swiftc -O -module-cache-path "$CLANG_MODULE_CACHE_PATH" -import-objc-header Sources/PrivateTouchBar.h \
  Sources/LRC.swift Sources/MusicReader.swift Sources/PlayerReader.swift Sources/MusicCacheLyrics.swift Sources/MusicAccessibility.swift Sources/OnlineLyrics.swift Sources/MainlandLyrics.swift Sources/Diagnostics.swift Sources/main.swift \
  build/PrivateTouchBar.o -framework AppKit -framework ApplicationServices -lsqlite3 -o build/TouchBarLyrics.app/Contents/MacOS/TouchBarLyrics
codesign --force --deep --sign - build/TouchBarLyrics.app
echo "build/TouchBarLyrics.app"
