#!/bin/zsh
# Builds "build/Tamil App.app" from the source code and the word lists in Data/. Downloads nothing.
set -eu
cd "$(dirname "$0")"
mkdir -p build

if (( $(sw_vers -productVersion | cut -d. -f1) < 15 )); then
  print "Tamil App needs macOS 15 or newer."; exit 1
fi
if ! xcode-select -p >/dev/null 2>&1; then
  print "Apple's Command Line Tools are needed. A window opens to install them. When that is done, run this again."
  xcode-select --install; exit 1
fi

# Some versions of the Command Line Tools come with an SDK that they cannot build SwiftUI apps with,
# next to an older one that works. So try them, newest first, unless you have chosen one yourself.
cat > build/check.swift <<'END'
import SwiftUI
struct Check: View { @State private var n = 0; var body: some View { Text("\(n)") } }
END
if [[ -z ${SDKROOT:-} ]]; then
  for sdk in "$(xcrun --show-sdk-path)" "$(xcode-select -p)"/SDKs/MacOSX*.*.sdk(NOn); do
    if SDKROOT=$sdk swiftc -typecheck build/check.swift 2>/dev/null; then export SDKROOT=$sdk; break; fi
  done
  if [[ -z ${SDKROOT:-} ]]; then
    print "Apple's tools on this Mac cannot build the app. Update them in System Settings > General > Software Update."; exit 1
  fi
fi

if [[ ! -f build/dictionary.sqlite || -n $(find Data Tools/build_database.py -type f -newer build/dictionary.sqlite) ]]; then
  print "Building the dictionary..."
  /usr/bin/python3 Tools/build_database.py Data build/dictionary.new
  mv -f build/dictionary.new build/dictionary.sqlite
fi

print "Building the app..."
swift build -c release --disable-index-store --product TamilApp

app="build/Tamil App.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/TamilApp "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns Tools/helper.py "$app/Contents/Resources/"
cp -c build/dictionary.sqlite "$app/Contents/Resources/" 2>/dev/null || cp build/dictionary.sqlite "$app/Contents/Resources/"
codesign --force --sign - "$app"
print "\nReady: $app ($(du -sh "$app" | cut -f1 | tr -d ' '))"
