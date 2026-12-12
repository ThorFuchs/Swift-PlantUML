# Contributing

Thanks for helping improve Swift-PlantUML. Open an issue for a reproducible bug
or a focused proposal before starting larger work, then submit a pull request
against `main`.

## Set up

Use macOS with Xcode 27.2 or newer (Swift 6.4). The package depends on
[Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz) and
[Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit), whose prebuilt
bridges SwiftPM downloads.

```sh
swift build
swift test                       # debug
swift test -c release            # release
Scripts/build-docc.sh            # DocC, symbol documentation and guide examples
node Tests/Engine/engine-test.mjs
SWIFT_PLANTUML_BENCHMARK=1 swift test -c release --filter RenderBenchmark
```

CI runs these steps and the iOS Simulator tests, and a Linux job that checks
the scripts, the engine in Node without code generation, and the bundle
against npm; see the [workflow](.github/workflows/ci.yml).

## Make a change

- Keep changes focused, and add a regression test for every behavioral fix.
- Document every public symbol with a DocC comment; `Scripts/build-docc.sh`
  fails on undocumented public API and on DocC warnings.
- Add an entry under the unreleased version in [CHANGELOG.md](CHANGELOG.md),
  and call out anything that breaks source compatibility.
- Follow the [engine package contract](Documentation/ENGINE-PACKAGE-CONTRACT.md)
  shared with the other engine packages.
- Keep rendering deterministic and the input self-contained: never let a
  diagram read files, the network, the clock or the environment.
- Keep shell scripts `shellcheck`-clean and files in the style of
  [`.editorconfig`](.editorconfig).
- Don't hand-edit the bundled engine, fonts or licence files; use
  `Scripts/update-upstream.sh` and `Scripts/update-fonts.sh` as described in
  [RELEASING.md](RELEASING.md).

## Licensing and conduct

Contributions are licensed under the [Apache License 2.0](LICENSE), section 5.
Follow the [Code of Conduct](CODE_OF_CONDUCT.md), and report vulnerabilities
privately as described in [SECURITY.md](SECURITY.md).
