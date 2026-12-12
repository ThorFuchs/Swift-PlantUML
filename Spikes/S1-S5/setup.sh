#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Fetches @plantuml/core 1.2026.10, checks its npm integrity, and turns the ES
# module into the classic script the spike loads (engine.js). Optional: the
# Viz.js reference (vizref/) and the graphviz-pure CLI (needs ../../../swift-graphviz).
set -eu
cd "$(dirname "$0")"
version=1.2026.10
integrity=sha512-m67zsiUiJGAUfrk7xM2i3b9Y8HPefXder+v7STblGZgW96GUOnJTCBfJAX1d9ElDzV9d7zrEJO9S7/FHfkaGMg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
(cd "$work" && npm pack "@plantuml/core@$version" --silent > /dev/null)
actual="sha512-$(openssl dgst -sha512 -binary "$work"/plantuml-core-$version.tgz | openssl base64 -A)"
[ "$actual" = "$integrity" ] || { echo "Integrity mismatch: $actual" >&2; exit 1; }
tar -xzf "$work"/plantuml-core-$version.tgz -C "$work"
for f in openiconic.js emoji.js themes.js; do cp "$work/package/$f" .; done
python3 -I - "$work/package/plantuml.js" engine.js <<'PY'
import sys
source = open(sys.argv[1], encoding="utf-8").read().rstrip("\n")
tail = "export{C as render,D as renderToString};"
assert source.endswith(tail) and source.count("export{") == 1, "unexpected module shape"
open(sys.argv[2], "w", encoding="utf-8").write(
    "(function(){\n" + source[: -len(tail)] + "\nglobalThis.__plantuml={render:C,renderToString:D};\n})();\n")
PY
if [ "${1:-}" = "--reference" ]; then
  mkdir -p vizref && (cd vizref && npm init -y > /dev/null && npm install --silent @viz-js/viz@3.24.0)
  cargo build --release --manifest-path gvcli/Cargo.toml
fi
echo "Ready: node run.mjs diagrams/*.puml (or bun run.mjs …)"
