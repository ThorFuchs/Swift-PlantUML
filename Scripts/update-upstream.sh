#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Replaces the bundled PlantUML engine with an exact npm version of @plantuml/core, or checks the bundle.
# Policy: adopt an upstream version only after it has been public for at least two weeks.
#   Scripts/update-upstream.sh <version>   download, verify the registry integrity, convert and record checksums
#   Scripts/update-upstream.sh --check     rebuild the bundle from Upstream.json and compare it with the committed files
# The engine is an ES module whose only export statement is its last line. The conversion replaces that line
# with an assignment to globalThis.__plantuml, so JavaScriptCore can evaluate it as a classic script; nothing
# else changes. themes.js, openiconic.js and emoji.js are copied unchanged.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/Sources/PlantUML/Resources/plantuml"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
PACKAGE="@plantuml/core"
FILES=(plantuml.js themes.js openiconic.js emoji.js)

if [[ "${1:-}" == "--check" ]]; then
  MODE=check
  VERSION="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["package"]["version"])' "$ROOT/Upstream.json")"
else
  MODE=update
  [[ $# -eq 1 && "$1" =~ ^1\.[0-9]{4}\.[0-9]+$ ]] || { echo "usage: Scripts/update-upstream.sh <version, such as 1.2026.10> | --check" >&2; exit 1; }
  VERSION="$1"
  PUBLISHED="$(npm view "$PACKAGE" time --json | python3 -I -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$VERSION")"
  python3 -I - "$PUBLISHED" <<'PY'
import datetime, sys
published = datetime.datetime.fromisoformat(sys.argv[1].replace("Z", "+00:00"))
age = datetime.datetime.now(datetime.timezone.utc) - published
print(f"published {published:%Y-%m-%d}, {age.days} days ago")
if age < datetime.timedelta(days=14):
    sys.exit("The version is younger than two weeks; wait before adopting it.")
PY
fi

INTEGRITY="$(npm view "$PACKAGE@$VERSION" dist.integrity)"
LICENSE_NAME="$(npm view "$PACKAGE@$VERSION" license)"
[[ "$LICENSE_NAME" == "MIT" ]] || { echo "$PACKAGE@$VERSION is licensed $LICENSE_NAME, not MIT" >&2; exit 1; }
(cd "$WORK" && npm pack "$PACKAGE@$VERSION" --silent > /dev/null)
TARBALL="$WORK/plantuml-core-$VERSION.tgz"
ACTUAL="sha512-$(openssl dgst -sha512 -binary "$TARBALL" | openssl base64 -A)"
[[ "$ACTUAL" == "$INTEGRITY" ]] || { echo "Tarball integrity $ACTUAL != registry $INTEGRITY" >&2; exit 1; }
tar -xzf "$TARBALL" -C "$WORK"

mkdir -p "$WORK/out"
python3 -I - "$WORK/package/plantuml.js" "$WORK/out/plantuml.js" <<'PY'
import sys
source = open(sys.argv[1], encoding="utf-8").read()
body = source.rstrip("\n")
tail = "export{C as render,D as renderToString};"
if not body.endswith(tail) or body.count("export{") != 1 or "import " in body[:200]:
    sys.exit("plantuml.js no longer has the expected module shape; review the conversion")
converted = ("// @plantuml/core, converted from an ES module by Scripts/update-upstream.sh.\n(function(){\n"
             + body[: -len(tail)] + "\nglobalThis.__plantuml={render:C,renderToString:D};\n})();\n")
open(sys.argv[2], "w", encoding="utf-8").write(converted)
PY
for file in themes.js openiconic.js emoji.js; do cp "$WORK/package/$file" "$WORK/out/$file"; done
cp "$WORK/package/LICENSE" "$WORK/out/LICENSE"

if [[ "$MODE" == check ]]; then
  for file in "${FILES[@]}"; do
    cmp -s "$WORK/out/$file" "$DEST/$file" || { echo "$file differs from the converted $PACKAGE@$VERSION" >&2; exit 1; }
  done
  cmp -s "$WORK/out/LICENSE" "$ROOT/Licenses/PlantUML-LICENSE.txt" || { echo "Licenses/PlantUML-LICENSE.txt differs" >&2; exit 1; }
  python3 -I - "$ROOT/Upstream.json" "$DEST" "$INTEGRITY" <<'PY'
import hashlib, json, pathlib, sys
manifest = json.load(open(sys.argv[1]))
if manifest["package"]["npmIntegrity"] != sys.argv[3]:
    sys.exit("Upstream.json's integrity differs from the registry")
for name, digest in manifest["files"].items():
    path = pathlib.Path(sys.argv[2]) / name
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        sys.exit(f"{name}: checksum differs from Upstream.json")
PY
  echo "The bundle matches $PACKAGE@$VERSION."
  exit 0
fi

mkdir -p "$DEST"
for file in "${FILES[@]}"; do cp "$WORK/out/$file" "$DEST/$file"; done
cp "$WORK/out/LICENSE" "$ROOT/Licenses/PlantUML-LICENSE.txt"
python3 -I - "$ROOT/Upstream.json" "$DEST" "$PACKAGE" "$VERSION" "$INTEGRITY" "${FILES[@]}" <<'PY'
import hashlib, json, pathlib, sys
path, dest, package, version, integrity, *files = sys.argv[1:]
manifest = json.load(open(path)) if pathlib.Path(path).exists() else {}
manifest["package"] = {"name": package, "version": version, "npmIntegrity": integrity}
manifest["files"] = {f: hashlib.sha256((pathlib.Path(dest) / f).read_bytes()).hexdigest() for f in files}
with open(path, "w") as out:
    json.dump(manifest, out, indent=2)
    out.write("\n")
PY
echo "Bundled $PACKAGE@$VERSION. Update PlantUMLRenderer.plantUMLVersion, run node Tests/Engine/engine-test.mjs,"
echo "and bump ArtworkKey.currentRevision if output can change."
