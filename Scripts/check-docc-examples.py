#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Type-check the complete Swift examples in the DocC guides."""
import pathlib
import re
import subprocess
import sys
import tempfile


ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Sources/PlantUML/PlantUML.docc"
GUIDES = ("GettingStarted", "RenderingAndExport", "ErrorsAndCaching")


def main():
    if len(sys.argv) < 2:
        raise SystemExit("usage: check-docc-examples.py <swift-module-directory> [<scratch-directory> [<xcframework-directory>...]]")
    # Binary dependencies, such as the Swift-VectorKit and Swift-GraphViz C bridges, are imported
    # through their XCFrameworks' module maps, which aren't in the module directory. Downloaded
    # XCFrameworks are under the scratch directory's artifacts; local ones are in the extra directories.
    module_maps = []
    roots = [pathlib.Path(sys.argv[2]) / "artifacts"] if len(sys.argv) >= 3 else []
    roots += [pathlib.Path(directory) for directory in sys.argv[3:]]
    for root in roots:
        for path in sorted(root.glob("**/*.xcframework/macos-*/**/module.modulemap")):
            module_maps += ["-Xcc", f"-fmodule-map-file={path}"]
    with tempfile.TemporaryDirectory(prefix="swift-plantuml-examples-") as directory:
        for guide in GUIDES:
            text = (CATALOG / f"{guide}.md").read_text(encoding="utf-8")
            examples = re.findall(r"```swift\n(.*?)\n```", text, re.DOTALL)
            complete = [example for example in examples if "import PlantUML" in example]
            if len(complete) != 1:
                raise SystemExit(f"Expected one complete PlantUML example in {guide}.md")
            source = pathlib.Path(directory) / f"{guide}.swift"
            source.write_text(complete[0] + "\n", encoding="utf-8")
            subprocess.run(
                ["xcrun", "swiftc", "-typecheck", "-module-cache-path", directory,
                 "-I", sys.argv[1], *module_maps, str(source)],
                check=True,
            )
            print(f"Type-checked {guide}.md", flush=True)


if __name__ == "__main__":
    main()
