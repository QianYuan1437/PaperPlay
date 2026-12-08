#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version: \([^+]*\).*/\1/p' pubspec.yaml)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
bundle=build/linux/x64/release/bundle
test -x "$bundle/paperplay"
mkdir -p dist
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$stage/opt/paperplay" "$stage/usr/bin" "$stage/usr/share/applications" "$stage/usr/share/icons/hicolor/256x256/apps" "$stage/DEBIAN"
cp -a "$bundle/." "$stage/opt/paperplay/"
cp LICENSE THIRD_PARTY_NOTICES.md README.md "$stage/opt/paperplay/"
cp -a licenses "$stage/opt/paperplay/"
python3 - "$stage/opt/paperplay/licenses" <<'PY'
import json, shutil, sys
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
config = Path('.dart_tool/package_config.json').resolve()
for package in json.loads(config.read_text())['packages']:
    root = Path(unquote(urlparse(urljoin(config.as_uri(), package['rootUri'])).path))
    license = root / 'LICENSE'
    if license.is_file():
        shutil.copyfile(license, Path(sys.argv[1]) / (package['name'] + '.txt'))
PY
ln -s /opt/paperplay/paperplay "$stage/usr/bin/paperplay"
cp assets/logo.png "$stage/usr/share/icons/hicolor/256x256/apps/paperplay.png"
cat > "$stage/usr/share/applications/io.github.qianyuan1437.paperplay.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=PaperPlay
Comment=Wallpaper video library and media player
Exec=paperplay
Icon=paperplay
Terminal=false
Categories=AudioVideo;Player;
StartupWMClass=io.github.qianyuan1437.paperplay
EOF
cat > "$stage/DEBIAN/control" <<EOF
Package: paperplay
Version: $version
Section: video
Priority: optional
Architecture: amd64
Maintainer: PaperPlay <noreply@github.com>
Depends: libgtk-3-0t64, libmpv2, libayatana-appindicator3-1, libkeybinder-3.0-0, libstdc++6, libgl1, libvulkan1, xdg-utils, xdg-desktop-portal
Recommends: fonts-noto-cjk, xdg-desktop-portal-gtk
Description: Wallpaper Engine video library and local media player
 Ubuntu 24.04 desktop application with video, audio and playlist support.
EOF
dpkg-deb --root-owner-group --build "$stage" "dist/PaperPlay-$version-ubuntu-24.04-amd64.deb"
tar -C "$stage/opt" -czf "dist/PaperPlay-$version-ubuntu-24.04-amd64.tar.gz" paperplay
printf '{"version":"%s","platform":"ubuntu-24.04-amd64","commit":"%s"}\n' "$version" "$(git rev-parse HEAD)" > "dist/PaperPlay-$version-linux-build-info.json"
(cd dist; sha256sum "PaperPlay-$version-ubuntu-24.04-amd64.deb" "PaperPlay-$version-ubuntu-24.04-amd64.tar.gz" "PaperPlay-$version-linux-build-info.json" > "PaperPlay-$version-linux-SHA256SUMS.txt")
