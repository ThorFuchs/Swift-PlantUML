#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Bundles Liberation Sans and Liberation Mono 2.1.5 (SIL OFL 1.1) from Ubuntu 24.04's fonts-liberation package,
# and the symbols they lack from DejaVu Sans 2.37 (subset-symbols.py, needs fonttools 4.69.1),
# or checks the bundled files against the checksums in Upstream.json.
#   Scripts/update-fonts.sh           download the package with apt, verify its version, copy and record the fonts
#   Scripts/update-fonts.sh --check   compare the bundled fonts with Upstream.json
# PlantUML's own width tables are Liberation Sans, and the same files measure text (CoreText) and draw it (VectorKit).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/Sources/PlantUML/Resources/fonts"
PACKAGE_VERSION="1:2.1.5-3"
SYMBOLS_VERSION="2.37-8"
FONTS=(LiberationSans-Regular.ttf LiberationSans-Bold.ttf LiberationSans-Italic.ttf LiberationSans-BoldItalic.ttf
       LiberationMono-Regular.ttf LiberationMono-Bold.ttf)

if [[ "${1:-}" == "--check" ]]; then
  python3 -I - "$ROOT/Upstream.json" "$DEST" <<'PY'
import hashlib, json, pathlib, sys
manifest = json.load(open(sys.argv[1]))
fonts = manifest["fonts"]["files"] | manifest["symbolFonts"]["files"]
for name, digest in fonts.items():
    if hashlib.sha256((pathlib.Path(sys.argv[2]) / name).read_bytes()).hexdigest() != digest:
        sys.exit(f"{name}: checksum differs from Upstream.json")
print(f"{len(fonts)} fonts match Upstream.json.")
PY
  exit 0
fi

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
(cd "$WORK" && apt-get download "fonts-liberation=$PACKAGE_VERSION" "fonts-dejavu-core=$SYMBOLS_VERSION")
dpkg-deb -x "$WORK"/fonts-liberation_*.deb "$WORK/root"
dpkg-deb -x "$WORK"/fonts-dejavu-core_*.deb "$WORK/root"
mkdir -p "$DEST"
for font in "${FONTS[@]}"; do cp "$WORK/root/usr/share/fonts/truetype/liberation/$font" "$DEST/$font"; done
cp "$WORK/root/usr/share/doc/fonts-liberation/copyright" "$ROOT/Licenses/Liberation-Fonts-OFL.txt"
python3 "$ROOT/Scripts/subset-symbols.py" "$WORK/root/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf" "$DEST"
python3 -I - "$ROOT/Upstream.json" "$DEST" "$PACKAGE_VERSION" "$SYMBOLS_VERSION" "${FONTS[@]}" <<'PY'
import hashlib, json, pathlib, sys
path, dest, version, symbols_version, *fonts = sys.argv[1:]
manifest = json.load(open(path)) if pathlib.Path(path).exists() else {}
manifest["fonts"] = {
    "name": "Liberation Fonts 2.1.5",
    "source": f"Ubuntu 24.04 fonts-liberation {version}",
    "license": "OFL-1.1",
    "files": {f: hashlib.sha256((pathlib.Path(dest) / f).read_bytes()).hexdigest() for f in fonts},
}
symbols = "DejaVuSans-Symbols.ttf"
manifest["symbolFonts"] = {
    "name": "DejaVu Sans 2.37, symbols only",
    "source": f"Ubuntu 24.04 fonts-dejavu-core {symbols_version}",
    "license": "Bitstream-Vera AND LicenseRef-Arev",
    "files": {symbols: hashlib.sha256((pathlib.Path(dest) / symbols).read_bytes()).hexdigest()},
}
with open(path, "w") as out:
    json.dump(manifest, out, indent=2)
    out.write("\n")
PY
echo "Bundled ${#FONTS[@]} fonts and the symbols. Bump ArtworkKey.currentRevision if they changed."
