#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: $0 <package.deb> <architecture> <minimum-ios-version>" >&2
  exit 2
fi

package="$1"
arch="$2"
minimum="$3"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

test "$(ar -t "$package")" = $'debian-binary\ncontrol.tar.gz\ndata.tar.gz'
ar -p "$package" data.tar.gz | tar -xzf - -C "$tmp"
for binary in \
  usr/bin/legacycamd \
  Applications/LegacyCam.app/LegacyCam \
  Library/MobileSubstrate/DynamicLibraries/LegacyCamSpringBoard.dylib \
  Library/PreferenceBundles/LegacyCamPrefs.bundle/LegacyCamPrefs; do
  xcrun lipo "$tmp/$binary" -verify_arch "$arch"
  xcrun otool -l "$tmp/$binary" | awk -v minimum="$minimum" '
    $1 == "cmd" { deployment = ($2 == "LC_BUILD_VERSION" || $2 == "LC_VERSION_MIN_IPHONEOS") }
    deployment && ($1 == "minos" || $1 == "version") && $2 == minimum { found = 1 }
    END { exit !found }'
  xcrun otool -l "$tmp/$binary" | awk '
    $1 == "cmd" && $2 == "LC_CODE_SIGNATURE" { signed = 1 }
    END { exit !signed }'
done

python3 - "$tmp" <<'PY'
from pathlib import Path
import plistlib
import struct
import sys

def check_png(path, size):
    with path.open("rb") as icon:
        header = icon.read(24)
    assert header[:8] == b"\x89PNG\r\n\x1a\n", path
    assert struct.unpack(">II", header[16:24]) == (size, size), path

root = Path(sys.argv[1])
app = root / "Applications/LegacyCam.app"
with (app / "Info.plist").open("rb") as info:
    primary = plistlib.load(info)["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"]
assert "AppIcon57x57" in primary and "AppIcon60x60" in primary
for pixels, icon in (
    (57, "AppIcon57x57.png"),
    (114, "AppIcon57x57@2x.png"),
    (120, "AppIcon60x60@2x.png"),
    (180, "AppIcon60x60@3x.png"),
):
    check_png(app / icon, pixels)

prefs = root / "Library/PreferenceLoader/Preferences/LegacyCamPrefs.plist"
with prefs.open("rb") as info:
    recipe = plistlib.load(info)
path = root / recipe["entry"]["icon"].lstrip("/")
for suffix, pixels in (("", 29), ("@2x", 58), ("@3x", 87)):
    check_png(path.with_name(path.stem + suffix + path.suffix), pixels)
PY
