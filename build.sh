#!/bin/bash
# Builds "Sophos Browser.app" with the Command Line Tools only — no Xcode needed.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Sophos Browser"
APP="${APP_NAME}.app"
ARCH="$(uname -m)"

echo "→ Compiling for ${ARCH}…"
rm -rf "$APP" .build
mkdir -p ".build" "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc \
  -O -whole-module-optimization \
  -swift-version 5 \
  -target "${ARCH}-apple-macosx13.0" \
  -framework AppKit -framework WebKit \
  Sources/*.swift \
  -o "$APP/Contents/MacOS/SophosBrowser"

cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -f AppIcon.icns ]; then
  cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# In-app artwork (the mark drawn in the sidebar and on the start page).
if [ -d Resources ]; then
  cp -R Resources/. "$APP/Contents/Resources/"
fi

echo "→ Signing (ad-hoc)…"
# Finder info / provenance xattrs make codesign refuse to seal the bundle, and
# Finder sometimes writes them back while the bundle is still being built, so
# strip and retry a couple of times.
signed=0
sign_output=""
for _ in 1 2 3 4 5; do
  xattr -cr "$APP" 2>/dev/null || true
  if sign_output=$(codesign --force --sign - "$APP" 2>&1); then
    signed=1
    break
  fi
  sleep 0.8
done
if [ "$signed" -ne 1 ]; then
  echo "  ! code signing failed — the app still runs locally, but Gatekeeper may complain:"
  printf '    %s\n' "$sign_output"
fi
# Strip again after signing: the seal covers file contents, but verification
# refuses a bundle that carries Finder metadata, and Desktop folders managed by
# a file provider hand it back within moments of the bundle being created.
xattr -cr "$APP" 2>/dev/null || true
if codesign --verify --strict "$APP" >/dev/null 2>&1; then
  echo "  ✓ signature verified"
fi

echo "✓ Built $(pwd)/${APP}"
du -sh "$APP" | awk '{print "  bundle size: "$1}'
