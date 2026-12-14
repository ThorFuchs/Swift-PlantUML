# Releasing

1. Update the changelog and verify the bundled version, checksums, licences and
   `NOTICE`. Check PlantUML's release notes and wait at least two weeks after
   upstream publication before adopting an update.
2. Run `swift test`, `swift test -c release`, `node Tests/Engine/engine-test.mjs`
   and `Scripts/build-docc.sh`.
3. Ensure CI passes on the release commit and the README requirements and
   supported-platform claims match the evidence.
4. Set the version and release date in `CITATION.cff` and the `from:` version
   in the README and `GettingStarted.md`.
5. Commit the release changes, create an annotated version tag on that commit,
   and publish release notes with the user-visible changes and the PlantUML
   and Graphviz versions. The Swift Package Index rebuilds the documentation for the new tag.

To update the engine, run `Scripts/update-upstream.sh <version>` with an exact
`@plantuml/core` version (it refuses versions younger than two weeks and
anything not licensed MIT), review the diff including `Licenses/`, update
`PlantUMLRenderer.plantUMLVersion`, run the Node engine test, and bump
`ArtworkKey.currentRevision` if output can change. `--check` verifies the
committed bundle against npm. `Scripts/update-fonts.sh` does the same for the
Liberation fonts.
