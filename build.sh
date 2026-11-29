#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p build/TouchBarLyrics.app/Contents/MacOS build/TouchBarLyrics.app/Contents/Resources
export CLANG_MODULE_CACHE_PATH="$PWD/build/ModuleCache"
cp Resources/Info.plist build/TouchBarLyrics.app/Contents/Info.plist
xcrun clang -fobjc-arc -O2 -c Sources/PrivateTouchBar.m -o build/PrivateTouchBar.o
xcrun swiftc -O -module-cache-path "$CLANG_MODULE_CACHE_PATH" -import-objc-header Sources/PrivateTouchBar.h \
  Sources/LRC.swift Sources/MusicReader.swift Sources/MusicCacheLyrics.swift Sources/MusicAccessibility.swift Sources/OnlineLyrics.swift Sources/Diagnostics.swift Sources/main.swift \
  build/PrivateTouchBar.o -framework AppKit -framework ApplicationServices -lsqlite3 -o build/TouchBarLyrics.app/Contents/MacOS/TouchBarLyrics
codesign --force --sign - build/TouchBarLyrics.app
echo "build/TouchBarLyrics.app"
