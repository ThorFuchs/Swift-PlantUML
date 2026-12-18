# Swift-PlantUML architecture plan

Status: being implemented. On 12 December 2026 the owner confirmed the
recommended runtime (D1), font (D2), no stdlib (D3), the exclusions (D4) and
bundling emoji (D6). Spikes S1–S5 passed; see
[SPIKE-RESULTS.md](SPIKE-RESULTS.md). D5 is no longer needed, and the sections
below are updated where the spikes changed the plan.

Swift-PlantUML renders [PlantUML](https://plantuml.com) text to SVG, PDF and
PNG on macOS and iOS, in-process and offline. There is no Java runtime, no
server and no subprocess. It follows the engine package contract shared with
Swift-Mermaid, Swift-ECharts, Swift-Vega-Lite and Swift-GraphViz.

## Upstream facts

| | |
| --- | --- |
| Engine | [`@plantuml/core`](https://www.npmjs.com/package/@plantuml/core) **1.2026.10**, published 2026-11-11, **MIT** (MIT from 1.2026.6; earlier npm versions were GPL-3.0) |
| Previous | 1.2026.9 (2026-10-17), 1.2026.8 (2026-09-06): monthly, in step with the jar |
| Build | the official TeaVM translation of PlantUML's Java code |
| Files | `plantuml.js` 3.2 MB, `viz-global.js` 1.4 MB (Viz.js 3.24, Graphviz 14.1.1 as WebAssembly), `themes.js` 0.3 MB, `emoji.js` 1.9 MB; an experimental Wasm GC build needs Safari 18.2 and is out of scope |
| API | `renderToString(lines, onSuccess, onError, {dark, maxSvgSize})`, asynchronous with an internal queue |

What `plantuml.js` 1.2026.10 needs (checked in the file):

- **A small DOM.** It builds the SVG with `document.createElementNS` (20
  call sites). It also uses `createElement` (4 sites), `importNode`,
  `getElementById`, `head` and `body`, mostly to inject `<script>` tags for
  themes and stdlib.
- **Text measurement.** Canvas `measureText` (2 call sites), with an SVG
  `getBBox` fallback. The Java code also has embedded LiberationSans width
  tables (`StringBounderEmbeddedFont`) for the deterministic SVG mode.
- **No `eval`, `new Function`, WebAssembly, `fetch`, XHR or Workers** in
  `plantuml.js`. WebAssembly only comes in with `viz-global.js`.
- **Host hooks:**
  - `globalThis.PLANTUML_VIZ`: a Graphviz engine with
    `instance().renderString(dot, …)`. Without one, PlantUML falls back to
    Smetana, its Java port of dot.
  - `PLANTUML_FILE_LOADER` and `PLANTUML_STDLIB_LOADER`: the only way to read
    includes.
  - `setTimeout` (3 call sites), `Math.random` (1) and `Date` (2).

## Runtime: JavaScriptCore plus Swift-GraphViz, no WebKit

The recommended design has no WebKit at all:

```
PlantUML text
  └─ JSContext (any thread, behind a lock)
       ├─ runtime.js, dom.js, canvas.js (Swift-DiagramKit, DiagramKitWeb): timers drained by the
       │              host, seeded Math.random, fixed Date; the DOM; canvas text metrics, PNG sprites
       ├─ prelude.js: installs those for the engine
       ├─ plantuml.js 1.2026.10 (unmodified)
       ├─ PLANTUML_VIZ    → Swift → Swift-GraphViz (graphviz-pure, Rust)  → dot SVG
       └─ measureText     → Swift → CoreText, with the bundled font
  → SVG string → output check
  → PDF and PNG via Swift-VectorKit (Rust, off the main actor)
```

- **JavaScriptCore, as in Swift-ECharts and Swift-Vega-Lite.**
  - `PlantUMLEngine` is a `Sendable` class with one long-lived context behind a
    lock.
  - `svg(_:options:)` is nonisolated and synchronous. The host runs
    `renderToString`, then drains the timer queue and microtasks until the
    callback fires or the budget runs out. That is the same retry pattern as
    Vega-Lite.
- **Graphviz through Swift-GraphViz.**
  - Class, component, use-case, state, object and deployment diagrams need dot.
  - `PLANTUML_VIZ.instance().renderString` calls a Swift function. That function
    hands the DOT to Swift-GraphViz's bridge and returns the SVG.
  - This replaces `viz-global.js`, so there is no WebAssembly in JavaScriptCore
    (JIT-less WebAssembly isn't available on iOS 17) and no second Graphviz
    copy. It also brings Graphviz 16.1 instead of 14.1.1.
  - PlantUML's DOT is purely geometric, and Swift-GraphViz's public
    `GraphvizEngine` accepts it with its full attribute policy. Spike S2 found
    the resulting PlantUML SVG byte-identical to the Viz.js reference.
- **PDF and PNG from Swift-VectorKit**, as in Swift-GraphViz.
  - They come from the SVG with the same bundled font that measured the text,
    so layout and drawing agree.
  - Rendering works off the main actor, and visionOS needs no WebKit path.
- **Fallback (Decision D1)**, if spike S1 fails: the offscreen `WKWebView` host
  with the unmodified package and `viz-global.js` (CSP `'wasm-unsafe-eval'`).
  That runs on the main actor and has no synchronous `svg`.

## Public API

Follows the contract with the prefix `PlantUML`:

```swift
public final class PlantUMLEngine: Sendable {
    public func svg(_ source: String, options: PlantUMLOptions = .init()) throws -> PlantUMLSVG
}
public struct PlantUMLSVG: Sendable, Equatable {
    public let svg: String
    public let size: CGSize               // points
    public func pdf(renderer: VectorRenderer = .init()) throws -> VectorPDF
    public func png(scale: Double = 2, renderer: VectorRenderer = .init()) throws -> VectorImage
}
@MainActor public final class PlantUMLRenderer { … }   // Artwork, cache, store, batch, view
public struct PlantUMLOptions: Hashable, Sendable, Codable {
    public var theme: String?             // a bundled theme name; nil = PlantUML's default
    public var dark: Bool                 // PlantUML's dark mode
    public var maximumDimension: Double   // default 16_384 pt
    public var idPrefix: String           // default "plantuml-"
}
```

- `PlantUMLView` (SwiftUI) follows the contract.
- A source without `@start…` is wrapped in `@startuml` and `@enduml`.
- Only one diagram per source is accepted. A second `@start…` is rejected with
  its position.

### Errors

- PlantUML reports syntax errors by drawing an error image that names the line.
  The engine reads the error from the `onError` callback, or from PlantUML's
  error result, and returns `.parse` with a 1-based line and a UTF-16 column
  where one is known.
- If the source was wrapped in `@startuml`, the line is shifted back to match
  what the caller wrote.
- **Spike S4** confirms that errors arrive as structured data rather than only as
  a picture.

## Security: data, not code

PlantUML has a preprocessor, so the source is a small program. Swift and the
host hooks close every way out:

| Surface | Mitigation |
| --- | --- |
| `!include`, `!includeurl`, `!includesub`, `!import`, `%load_json`, `!theme … from` | `PLANTUML_FILE_LOADER` fails every request. `PLANTUML_STDLIB_LOADER` serves only the bundled set (Decision D3). Swift also rejects `!includeurl` and any `http:`, `https:`, `file:` or `ftp:` in include, theme and image directives as a parse error, before the engine runs |
| `<img:…>`, sprite URLs, `[[url]]` links | Rejected in Swift when they name a URL or a file. The output check also removes any `href`, `xlink:href` or `<image>` that isn't `#…` or `data:image/png` / `data:image/svg+xml` from PlantUML's own sprites (the exact list comes from Spike S3) |
| `javascript:` links | Never enabled (`PLANTUML_ALLOW_JAVASCRIPT_IN_LINK` stays unset) |
| `%getenv`, `%date`, `%now` | `%getenv` returns nothing (there is no environment in the context). `Date` is fixed in the prelude, so output is deterministic |
| Preprocessor loops and recursion (`!while`, `!procedure`, `!function`) | PlantUML's own limits stop both in about 120 ms (Spike S5), and the source length limit bounds the rest |
| Large output | `maxSvgSize`, `maximumDimension` and VectorKit's pixel limit |
| Script-tag injection for themes and stdlib | The DOM shim's `<script>` elements never load anything. The stdlib loader evaluates only the bundled `themes.js`, `openiconic.js` and `emoji.js` (data: SVG paths and theme text) and refuses every other name |

As in every package, the output isn't a sanitization boundary. It is checked to
contain only drawing elements.

## Determinism

- `Math.random` is seeded, `Date` is fixed, IDs are renumbered under
  `idPrefix`, and the `<?plantuml-src …?>` processing instruction is removed.
  It would carry the source into the output.
- Text widths come from CoreText with a bundled font (**Decision D2**).
  PlantUML's default `SansSerif` is mapped to it. VectorKit draws with the same
  font file.
- `Date`'s local-time methods are pinned to UTC, so `%date` doesn't follow the
  device's time zone.
- Graphviz layout is deterministic (Swift-GraphViz guarantees identical SVG on
  every platform).

## Scope of diagram types

| Group | Types | Layout |
| --- | --- | --- |
| Without Graphviz | sequence, activity (new syntax), mind map, WBS, Gantt, chronology, timing, JSON, YAML, Salt, EBNF, regex, network (nwdiag), board, files | PlantUML itself |
| With Graphviz | class, object, component, deployment, use case, state, legacy activity | Swift-GraphViz |
| Excluded | Ditaa (licence unclear in the MIT build), `<latex>` and `@startlatex` (JLaTeXMath isn't in the MIT build), `@startdot` (use Swift-GraphViz directly) | rejected with a clear error |

## Licences

- `@plantuml/core` is MIT. Swift-PlantUML ships `plantuml.js` and `themes.js`
  unmodified and records their npm integrity in `Upstream.json`.
- Graphviz comes with Swift-GraphViz (EPL-2.0, already documented there), as a
  package dependency. No Graphviz code is bundled here.
- The bundled font's licence goes in `Licenses/`.
- The stdlib, if any, is listed per library (Decision D3), because the
  PlantUML stdlib's libraries have their own licences.

## Dependencies

- **Swift-VectorKit** `from: "0.1.0"` for PDF and PNG.
- **Swift-GraphViz** `from: "0.1.0"`, through its public `GraphvizEngine`.
- **Swift-JSON** only if options grow JSON input. Not planned.

## Tests and CI

The contract's suites apply, plus:

- A golden gallery of about 25 diagrams, at least one of each supported type.
  Each is byte-compared and also rendered to PDF.
- The security suite: every include form, URLs in each directive, `<img:>`,
  links, `%getenv`, a deep `!while` and recursion, and a second `@start`.
- A comparison suite on macOS CI only. It runs the same gallery through the
  unmodified package in WebKit and compares node positions within a tolerance.
  This catches drift in the DOM shim.
- A Node engine test like Swift-Vega-Lite's: `vm` with code generation off, the
  same prelude, and a stub Graphviz that answers from recorded SVGs.

## Spikes before implementation

| # | Question | Pass criterion |
| --- | --- | --- |
| S1 | Does `plantuml.js` run in a JSContext with the minimal DOM shim, host-drained timers and CoreText `measureText`? | Sequence, activity, mind map, Gantt and JSON diagrams render |
| S2 | Does Svek read graphviz-pure's SVG (node colours, polygons, paths)? | Class, component and state diagrams match the WebKit and Viz.js reference within 1 pt |
| S3 | Which `href` and `<image>` forms PlantUML emits for sprites and emoji | An exact list for the output check |
| S4 | Are syntax errors structured (line and message)? | `.parse` with a line for 10 typical mistakes |
| S5 | Do preprocessor loops and recursion stop? | `!while 1` and unbounded recursion end with an error within 2 s, and the context stays usable |
| S6 | Timings | Warm sequence diagram under 50 ms, class diagram under 150 ms on an M-class Mac |

## Decisions for the owner

- **D1:** Runtime. Recommended: JavaScriptCore + Swift-GraphViz + VectorKit, no
  WebKit, if S1 and S2 pass. Otherwise WebKit with the unmodified package.
- **D2:** The bundled font. Recommended: Liberation Sans (OFL). PlantUML's own
  embedded width tables are LiberationSans, so measurement and drawing agree
  with PlantUML's deterministic mode.
- **D3:** Stdlib. Recommended for 0.1: none, with `!include <…>` rejected.
  Later, add a small allow-list (for example C4-PlantUML, MIT) with its
  licences.
- **D4:** Ditaa and LaTeX excluded in 0.1. Recommended: yes.
- **D5:** dropped after S2. No Swift-GraphViz change is needed.
- **D6 (new):** Bundle `emoji.js` (1.9 MB) so `<:emoji:>` works, or leave it
  out and reject emoji. Recommended: bundle it; it is data only (SVG paths).

## Contract changes this package brings

- The host table gets "JavaScriptCore with a host DOM shim" and "native Rust
  engine via another engine package".
- The format table gets PlantUML, with PDF and PNG from Swift-VectorKit.
