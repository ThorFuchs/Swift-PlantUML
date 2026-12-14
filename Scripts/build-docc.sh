#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Build and validate the public documentation without external dependencies.
# Usage: Scripts/build-docc.sh [scratch-directory] [output-archive]
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
scratch=${1:-"$root/.build/docc-build"}
output=${2:-"$root/.build/PlantUML.doccarchive"}
mkdir -p "$scratch" "$(dirname -- "$output")"
scratch=$(CDPATH='' cd -- "$scratch" && pwd)
output="$(CDPATH='' cd -- "$(dirname -- "$output")" && pwd)/$(basename -- "$output")"
cd "$root"
swift package --scratch-path "$scratch" dump-symbol-graph --skip-synthesized-members
symbol=$(find "$scratch" -type f -name PlantUML.symbols.json -print -quit)
test -n "$symbol"
symbol_dir=$(dirname -- "$symbol")
# The module's own graph plus its extensions of other modules, such as PlantUML@SwiftUICore.
python3 Scripts/check-symbol-documentation.py "$symbol_dir" PlantUML
module_dir=$(swift build --scratch-path "$scratch" --show-bin-path)
# DOCC_XCFRAMEWORK_DIRS adds directories with local XCFrameworks, such as an unreleased dependency's Artifacts.
# shellcheck disable=SC2086
python3 Scripts/check-docc-examples.py "$module_dir" "$scratch" ${DOCC_XCFRAMEWORK_DIRS:-}
temp=$(mktemp -d "${TMPDIR:-/tmp}/swift-plantuml-docc.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT HUP INT TERM
cp "$symbol_dir"/PlantUML.symbols.json "$symbol_dir"/PlantUML@*.symbols.json "$temp/"
xcrun docc convert Sources/PlantUML/PlantUML.docc --additional-symbol-graph-dir "$temp" \
  --fallback-display-name PlantUML --fallback-bundle-identifier io.github.thorfuchs.swift-plantuml \
  --fallback-bundle-version 1.0.0 --output-path "$output" --warnings-as-errors \
  --experimental-documentation-coverage --coverage-summary-level detailed
printf 'Documentation archive: %s\n' "$output"
