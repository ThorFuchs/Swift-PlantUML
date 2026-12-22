# Swift-PlantUML

[![Version](https://img.shields.io/github/v/tag/ThorFuchs/Swift-PlantUML?sort=semver&filter=%21bridge-%2A&label=version)](https://github.com/ThorFuchs/Swift-PlantUML/tags)
[![CI](https://github.com/ThorFuchs/Swift-PlantUML/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-PlantUML/actions/workflows/ci.yml)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://www.swift.org)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%20%7C%20iOS%2018-lightgrey.svg)](#requirements)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

[PlantUML](https://plantuml.com) diagrams for SwiftUI and document export on
macOS and iOS: rendered on the device into deterministic SVG, vector PDF and
PNG, without a server, a Java runtime or WebKit.

- **The real PlantUML.** PlantUML 1.2026.10's official JavaScript build runs in
  JavaScriptCore: sequence, activity, class, component, state, use case,
  deployment, object, mind map, WBS, Gantt, JSON, YAML, Salt, timing and more.
- **Graphviz built in.** Graph diagrams are laid out by Graphviz 16.1 through
  [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz): no `dot` binary.
- **Vector PDF without WebKit.** [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit)
  draws the SVG with the same bundled fonts that measured the text.
- **Self-contained diagrams.** Includes, URLs, JSON loading and images are
  rejected with their position; links are removed; the SVG is checked.
- **Deterministic.** The same source gives the same bytes on every device.

```swift
import PlantUML

PlantUMLView("""
    Alice -> Bob : request
    Bob --> Alice : response
    """)

let artwork = try await PlantUMLRenderer.shared.render("class Renderer\nRenderer --> Artwork")
let pdf = artwork.pdf               // vector PDF
let png = try artwork.png(scale: 2) // PNG at 2x
let svg = try PlantUMLEngine.shared.svg("A -> B").svg // any thread
```

## Examples

[Examples/Catalog](Examples/Catalog) holds the official example catalogue:
24 diagram types, from sequence and class diagrams to charts, Chen ER, EBNF and
packet diagrams, each with a simple, an advanced and a showcase example, and 26
variations such as swimlanes, scatter charts and overlapping messages. Every
example is rendered by the tests, in light and dark mode.

## Installation

```swift
.package(url: "https://github.com/ThorFuchs/Swift-PlantUML.git", from: "0.2.1"),
```

Add the product `PlantUML` to your target. SwiftPM downloads the prebuilt
Graphviz and VectorKit bridges; no Rust or Java toolchain is needed.

## Performance

Release build on the GitHub Actions `xcode-27` macOS runner (Xcode 27.2), measured
by `SWIFT_PLANTUML_BENCHMARK=1 swift test -c release --filter RenderBenchmark`
(CI run of 2026-12-15 on `d551447`; absolute times vary with hardware and load):

| Step | Time |
| --- | --- |
| First SVG (JavaScriptCore context, PlantUML evaluation, sequence diagram) | 1,662 ms |
| `prewarm()` | 317 ms |
| Warm SVG of 10 diagram types | 2,211 ms in total (72–368 ms each) |
| PDF of a class diagram (Swift-VectorKit) | 7.9 ms |
| Warm batch of 10 diagrams, SVG and PDF | 2,975 ms |
| Cache hits for 10 diagrams | 1.2 ms |

## Requirements

- Swift 6.4 tools and Xcode 27.2 or newer.
- macOS 15 or iOS 18. visionOS isn't supported yet: the Rust bridges of the
  dependencies have no visionOS build.

## How it works

PlantUML's JavaScript build expects a browser. A small bundled script gives
it the parts it uses: SVG elements, a serializer, text measurement backed by
CoreText with the bundled fonts, and timers that the engine runs
itself. Graphviz requests go to Swift-GraphViz. See
[Documentation/ARCHITECTURE-PLAN.md](Documentation/ARCHITECTURE-PLAN.md) and
[Documentation/SPIKE-RESULTS.md](Documentation/SPIKE-RESULTS.md).

Not supported: Ditaa, LaTeX and math diagrams (not in PlantUML's MIT build),
the standard library (`!include <C4/…>`), and `@startdot` (use Swift-GraphViz).
The bundled build also doesn't include chronology, files, board, Git, HCL,
wire, flow, BPM, def and explain diagrams. These are rejected with
`PlantUMLError.parse` at their `@start…` line, with a suggestion of what to use
instead, and so are network and packet diagrams written inside `@startuml`
(use `@startnwdiag` and `@startpacketdiag`).

Two constructs make the bundled engine crash, and are reported as parse errors
at their line: horizontal rules (`----`, `== Title ==`) in `@startcreole`
diagrams, and a colour set only inside a `<style>` `@media` block, without a
light value for the same element and property. Engine bugs like these, and
the workarounds the example catalogue uses, are listed in
[Documentation/KNOWN-UPSTREAM-ISSUES.md](Documentation/KNOWN-UPSTREAM-ISSUES.md).

## Security and limits

Includes, URLs, JSON loading and images are rejected with their line and column,
links are removed, `%getenv` returns nothing and `%date` a fixed date, so a
diagram can't reach outside itself or depend on the device. The SVG is checked
to contain only drawing elements, and each render has a deadline.

See the [security guide](Sources/PlantUML/PlantUML.docc/SecurityAndLimits.md)
for the details and their limits, and report vulnerabilities privately as
described in [SECURITY.md](SECURITY.md).

## Documentation

The DocC reference and guides are published on the [Swift Package
Index](https://swiftpackageindex.com/ThorFuchs/Swift-PlantUML). Run
`Scripts/build-docc.sh` to validate and build them locally.

## Related projects

Swift-PlantUML is one engine of the Swift diagram family.
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) puts it and the
other engines behind one API, and
[Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery)
shows them side by side.

| Package | What it is |
| --- | --- |
| [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) | One API for every engine below: a registry that finds the engine by fence or file extension, shared request, artwork and error types, and the adapters. Apps that show more than one kind of diagram depend on this. |
| [Swift-Mermaid](https://github.com/ThorFuchs/Swift-Mermaid) | Mermaid diagrams (flowcharts, sequence, class, state, Gantt and more), drawn by bundled Mermaid in offscreen WebKit. |
| [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz) | DOT graphs with all eight Graphviz layout engines, from a Rust port of Graphviz linked into the app. |
| [Swift-Vega-Lite](https://github.com/ThorFuchs/Swift-Vega-Lite) | Vega-Lite charts from JSON, drawn in JavaScriptCore. |
| [Swift-ECharts](https://github.com/ThorFuchs/Swift-ECharts) | Apache ECharts charts from JSON, drawn in JavaScriptCore. |
| [Swift-AntV](https://github.com/ThorFuchs/Swift-AntV) | AntV G2 charts from JSON, drawn in JavaScriptCore. |
| [Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit) | SVG to vector PDF and PNG without WebKit; the shared rendering core of the engines. |
| [Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery) | A macOS demo app with every engine's examples side by side and a playground. |

## Contributing and support

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request, ask
questions and report bugs as described in [SUPPORT.md](SUPPORT.md), and report
vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Everyone
taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

Swift-PlantUML is licensed under [Apache-2.0](LICENSE). It bundles PlantUML
(MIT), the Liberation fonts (OFL-1.1) and DejaVu Sans (Bitstream Vera
licence); see [NOTICE](NOTICE) and [Licenses/THIRD-PARTY.md](Licenses/THIRD-PARTY.md). It isn't affiliated with
the PlantUML project.
