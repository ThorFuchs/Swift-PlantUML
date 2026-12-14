# Engine package contract

The engine packages wrap a rendering engine in a Swift package with the same
architecture, API shape, output formats and project setup. This document is
the contract they all follow, and the checklist for wrapping another engine.
It is identical in every engine package's repository; change it in all of
them together.

| Package | Engine | Host | PDF |
| --- | --- | --- | --- |
| Swift-Mermaid | Mermaid | WebKit | WebKit |
| Swift-KaTeX | KaTeX | JavaScriptCore, WebKit for artwork | WebKit |
| Swift-ECharts | Apache ECharts | JavaScriptCore | Swift-VectorKit (WebKit on visionOS) |
| Swift-Vega-Lite | Vega-Lite and Vega | JavaScriptCore | Swift-VectorKit (WebKit on visionOS) |
| Swift-PlantUML | PlantUML (JavaScript build) | JavaScriptCore with a DOM prelude; Graphviz from Swift-GraphViz | Swift-VectorKit |
| Swift-AntV | AntV G2 | JavaScriptCore with a DOM prelude | Swift-VectorKit |
| Swift-GraphViz | graphviz-pure | native Rust | Swift-VectorKit |
| Swift-Typst | Typst | native Rust | Typst |
| Swift-VectorKit | usvg, krilla, resvg | native Rust | – (the shared PDF and PNG core) |

The packages with a JavaScript engine follow every section. The native
packages (Swift-GraphViz, Swift-Typst, Swift-VectorKit) have their own,
smaller API and follow the sections on platforms, native bridges,
determinism, security, upstream, licences and the repository.

## Platforms

Every package supports macOS 15 and iOS 18 or later, and visionOS 2 or later
where its dependencies allow it. Packages that link a Rust bridge don't
support visionOS yet: Rust's visionOS targets are tier 3, without a prebuilt
standard library. The floor is the same everywhere, so no package raises it
on its own; raising it is a breaking change in every package at once.

## Architecture

An engine package bundles one pinned upstream engine and runs it locally,
offline, in the host that the engine needs:

| Host | Use when the engine | Isolation | Example |
| --- | --- | --- | --- |
| WebKit (`WKWebView`, offscreen) | needs a real browser: CSS layout, foreign objects | main actor; JavaScript runs in WebKit's separate WebContent process | Mermaid, KaTeX artwork |
| JavaScriptCore (`JSContext` or its C API) | produces strings without a DOM | any thread, behind a lock | KaTeX HTML and MathML, ECharts and Vega-Lite SVG |
| JavaScriptCore with a DOM prelude | builds SVG through a few DOM calls and measures text through a canvas | any thread, behind a lock | PlantUML, AntV G2 |
| Native Rust (prelinked XCFramework) | is written in Rust, or is a stable standard with a Rust port | any thread | Typst, Graphviz, the PDF core |

Prefer the least powerful host that works: JavaScriptCore over WebKit, and a
DOM prelude over WebKit when the engine needs only a few DOM calls. WebAssembly
is kept as an option for later; no package needs it now.

### One PDF path

Engines produce SVG, and Swift-VectorKit turns it into vector PDF and PNG, off
the main actor, with searchable text. The SVG in `Artwork` is then the same
string that the nonisolated `svg(_:options:)` returns. WebKit draws PDF only
where VectorKit isn't available (visionOS) or where the engine's output needs
a browser to lay out (Mermaid and KaTeX for now; VectorKit's `SVGFlattener`
is the path to move them). Text is measured and drawn with the same fonts:
CoreText's system fonts with VectorKit's CoreText font set, or fonts bundled
with the package (Liberation Sans in Swift-PlantUML and Swift-AntV).

### JavaScriptCore contexts

- Shims for globals the engine expects but JavaScriptCore lacks (`console`,
  timers, `requestAnimationFrame`) are defined in the package's own script,
  which loads before the engine. They never schedule work.
- The host may give the engine Swift functions, such as CoreText text
  measurement for layout. Such a bridge is pure, deterministic and safe to call
  from any thread, and never touches the network or the file system.
- One long-lived context per engine object, created on first use and guarded
  by a lock.
- A DOM prelude provides only what the engine calls: elements, attributes,
  a serializer, `getBBox` for text, and a canvas 2D context whose
  `measureText` comes from CoreText. Its `<script>` elements never load, and
  `fetch`, `XMLHttpRequest` and `WebSocket` are absent. An engine whose type
  checks need `Image` gets an inert class whose constructor throws, so nothing
  can be loaded through it. Timers and
  animation frames are queued for the host, which runs them until the render
  completes; the clock is fixed and `Math.random` is seeded for each render.
- JavaScriptCore can't interrupt a script. An engine whose layout can run for
  long gets a deadline per render: the render runs on a thread with a large
  stack, a missed deadline returns `engine` at once, and the engine continues
  with a fresh context while the abandoned script finishes and is discarded
  (Swift-PlantUML).
- A package may also build its JavaScriptCore engine on Linux, where the
  system's `libjavascriptcoregtk-4.1` provides the same C API as Apple's
  framework. On Linux it builds only the platform-independent part: the
  engine, the options, `ArtworkKey` and the error types. `Package.swift`
  leaves the Apple-only files out there and links the library through a
  system-library target; `WebRenderHost.swift` stays unchanged. Keys use a
  SHA-256 implemented in the package instead of CryptoKit, with identical
  digests on every platform. Artwork and SwiftUI remain Apple-only. Swift-KaTeX
  does this for HTML and MathML.

## Shared WebKit host

`Sources/<Module>/WebRenderHost.swift` is the same file in every engine
package. It loads one bundled page, blocks HTTP and HTTPS with a content rule,
rejects navigation away from the page, passes input only as
`callAsyncJavaScript` arguments, serializes work in FIFO order with a queue
deadline, bounds every WebKit operation with its own deadline, discards the
page after a timeout or a WebContent crash, and can unload the page when idle.

Packages that don't use WebKit leave the host out.

`WebRenderHost.swift` SHA-256: `6ff39ed1b7bc6781a5a3f4f37c44bbcf6d6355de3360e76b34ba48ad6f769652`

A test in each package checks this checksum. To change the host, change it in
every package, then update the checksum here and in every copy of this document.

## Native Rust bridges

- A Rust engine is built into one XCFramework with a static library per
  platform, prelinked so that it exports only its C API (`exports.txt`). Two
  bridges can then share an app without duplicate Rust symbols.
- The XCFramework is published as a `bridge-v…` GitHub release asset and
  referenced by URL and checksum in `Package.swift`; a local build in
  `Artifacts/` takes precedence for contributors. `Scripts/publish-bridge-release.sh`
  creates the release, runs the release workflow, checks the checksum and opens
  the pull request that points `Package.swift` at it.
- Every exported function catches panics; inputs and outputs are UTF-8 buffers
  with lengths; results are freed by the caller through the C API.
- The bridge builds target the platform floor.

## Input

- Text languages (Mermaid, TeX) are passed as they are. Structured input is
  JSON only (RFC 8259), so it can't contain JavaScript functions or comments.
- Swift validates the input before the engine sees it: size, syntax with
  UTF-16 positions, and anything that would load or link an external resource
  (URLs, `image://`, `data:`, link keys), which is rejected as a parse error.

## Public API

Names use the package's prefix `X`, such as `Mermaid` or `KaTeX`. A package
may add domain parameters (KaTeX's display mode, font size and color) and
domain types (`MathView`, `InlineMath`), but keeps this shape.

```swift
@MainActor public final class XRenderer {
    public static let shared: XRenderer
    public init(store: any ArtworkStore = MemoryArtworkStore())
    public var store: any ArtworkStore

    public func render(_ source: String, …, options: XOptions) async throws -> Artwork
    public struct Request: Hashable, Sendable { … }
    public func render(batch: [Request]) async throws -> [Result<Artwork, XError>]
    public func cached(_ source: String, …, options: XOptions) -> Result<Artwork, any Error>?
    public nonisolated static func artworkKey(_ source: String, …, options: XOptions) throws -> ArtworkKey

    public func prewarm() async
    public func reset()

    public nonisolated static let engineVersion: String     // opaque; changes when output can change
    public nonisolated static let <engine>Version: String   // the bundled upstream version
    public nonisolated static let maximumSourceLength: Int
}
```

A package whose engine produces strings without WebKit (HTML, MathML, SVG)
also offers them as nonisolated, synchronous methods on the renderer and on
a `Sendable` engine class (`KaTeXEngine`, `EChartsEngine`).

- **Options.** `XOptions` (or `XRenderOptions`) is `Hashable`, `Sendable` and
  `Codable` where possible, and has a stable textual `digest` for keys.
- **Batches.** `render(batch:)` holds the host once, answers from the caches
  and the store first, keeps request order, and returns one result per
  request. It throws only `CancellationError`.
- **Caching.** Each renderer has a bounded in-memory cache of artwork and parse
  errors. Engine failures and invalid arguments aren't cached. `cached` reads
  only that cache.
- **Persistence.** `ArtworkStore` is an `async`, `Sendable` protocol with
  `artwork(for:)` and `store(_:for:)`; `MemoryArtworkStore` is the default. The
  renderer asks the store before drawing and saves what it draws; parse errors
  aren't stored. `ArtworkKey` is `Hashable`, `Codable` and `Sendable`, covers the
  source's SHA-256, the options' digest, the upstream version and a
  `currentRevision`, and has a SHA-256 `digest` for file names.
- **Lifecycle.** `prewarm()` loads the page and the engine and never throws.
  `reset()` empties the in-memory caches and unloads the page when idle; it
  doesn't empty the store.
- **Robustness.** A WebKit timeout discards the page; the renderer tries the
  work once more on a fresh page before it reports an engine failure.

## Errors

```swift
public enum XError: Error, Sendable, Equatable {
    case parse(XDiagnostic)       // the engine rejected the source
    case tooLong                  // the source exceeds maximumSourceLength
    case invalidOptions(String)   // an argument is invalid: options, color, size, scale, ID prefix
    case engine(String)           // WebKit or the engine failed or timed out; transient
}

public struct XDiagnostic: Hashable, Sendable, Codable, CustomStringConvertible, ExpressibleByStringLiteral {
    public var message: String
    public var line: Int?          // 1-based
    public var column: Int?        // 1-based, UTF-16 code units
    public var utf16Offset: Int?   // 0-based, UTF-16 code units
}
```

Positions refer to the source the caller passed. UTF-16 units match `NSRange`
and text views; `String.Index(utf16Offset:in:)` converts them. Cancellation is
always `CancellationError`, never wrapped.

## Artwork and formats

`Artwork` is an immutable, `Sendable`, `Codable` final class with a public
initializer, `pdf` (one page, transparent background), `size` in points,
`baseline` from the top, `engineVersion`, `png(scale:) throws -> Data` and
`maximumPixelCount` (64,000,000). PNG output is sRGB with transparency and
resolution metadata of `72 × scale` pixels per inch, so apps place it at `size`.
`png(scale:)` reports an invalid scale or an oversized image as
`invalidOptions` and drawing or encoding failures as `engine`.

| Format | Mermaid | KaTeX | ECharts | Vega-Lite | PlantUML | AntV | Source |
| --- | --- | --- | --- | --- | --- | --- | --- |
| PDF | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | Swift-VectorKit; WebKit for Mermaid, KaTeX and on visionOS |
| PNG | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | rasterized PDF |
| SVG | ✓ | – | ✓ | ✓ | ✓ | ✓ | the engine; KaTeX has no SVG output |
| HTML | – | ✓ | – | – | – | – | JavaScriptCore, with the stylesheet and fonts |
| MathML | – | ✓ | – | – | – | – | JavaScriptCore |

Offer every format the engine produces natively, plus PDF and PNG. Don't
convert between vector formats in Swift; Apple platforms have no PDF-to-SVG
or HTML-to-SVG conversion.

## SwiftUI

- A view type that renders asynchronously, shows a progress indicator, falls
  back to the source with a short reason on failure, offers **Show Source** and
  **Copy Source**, and exposes the source to VoiceOver.
- The renderer comes from an environment modifier (`.mermaidRenderer(_:)`,
  `.mathRenderer(_:)`, `.echartsRenderer(_:)`, `.vegaLiteRenderer(_:)`,
  `.plantUMLRenderer(_:)`, `.g2Renderer(_:)`) and defaults to `shared`.
- The view never upscales unless asked, keeps the aspect ratio, and re-renders
  only when its inputs change. Cached results appear without a progress state.

## Concurrency

- Renderers are `@MainActor`. Only coordination runs there: JavaScript and
  layout run in JavaScriptCore off the main actor or in WebKit's WebContent
  process, and VectorKit draws PDF off the main actor.
- All work is `async`, cancellable and bounded by deadlines. Results and
  options are `Sendable`.
- JavaScriptCore engines are `Sendable` classes that serialize calls on a lock
  and can be used from any thread. Renderer methods that use them hop off the
  main actor.
- `Artwork.png(scale:)` and `Codable` work on any thread.

## Determinism and limits

- The same input, options and `engineVersion` produce the same output on the
  same operating system. Reseed randomness and renumber generated IDs where
  the engine doesn't.
- Bump `engineVersion` (through `ArtworkKey.currentRevision`) whenever output
  for the same input can change, including changes to the page script.
- Bound input size (`maximumSourceLength`), engine work (the engine's own
  limits) and every WebKit operation.

## Security

- The engine runs in its most restrictive mode (Mermaid `strict`, KaTeX
  `trust: false` by default, ECharts without animation and with JSON-only
  input, Vega-Lite with Vega's expression interpreter instead of generated
  JavaScript and a loader that refuses every request, PlantUML without file
  or standard-library loaders, AntV G2 with JSON-only input and G2's
  expression interpreter). Source can't change security settings or limits.
- Swift rejects, with their position, inputs that would load or link anything
  outside the source: URLs, includes, fetched data, images.
- SVG that leaves the package is checked to contain only drawing elements,
  without scripts, event handlers or references outside itself.
- No network: a content rule blocks HTTP and HTTPS, and the page's Content
  Security Policy allows only bundled resources.
- Values copied into stylesheets or markup are validated in Swift first.
- Output isn't a sanitization boundary; the documentation says so.

## Upstream and licences

- `Scripts/update-upstream.sh` installs exact npm versions, verifies their
  registry integrity (through a lockfile where the package bundles several),
  and records file checksums in `Upstream.json`; `--check` rebuilds and
  compares in CI. The bundled engine is never edited by hand; a mechanical
  conversion (an ES module to a classic script, one esbuild bundle) is part of
  the script. Rust crates are pinned in `Cargo.lock` and checked by
  `Scripts/check-dependency-age.py`.
- Every upstream version, npm package, crate and GitHub Action is adopted only
  after it has been public for two weeks; Dependabot waits as long.
- `Licenses/` holds the upstream licence, its `NOTICE` where it has one, and
  the licence of every bundled component and font, listed in
  `Licenses/THIRD-PARTY.md`; `NOTICE` points to them. Where npm resolves
  dependency ranges, the inventory comes from the engine's source map; where
  the engine pins exact versions, from the lockfile. A test checks
  `Upstream.json` and the inventory.

## Tests, CI and documentation

- Swift Testing suites, with WebKit suites serialized. Tests cover rendering,
  errors and positions, caching, the store, batches, cancellation, timeouts,
  determinism, PNG, `Codable` and the SwiftUI view.
- An opt-in benchmark (`SWIFT_<ENGINE>_BENCHMARK=1 swift test -c release
  --filter …Benchmark`) prints cold, prewarmed, warm, batch and cache-hit times;
  the README publishes the numbers.
- CI: macOS debug and release tests, the benchmark, DocC with every public
  symbol documented and the guide examples type-checked, the example gallery,
  iOS Simulator tests and a visionOS build where supported; a Linux job checks scripts and
  manifests, and a package that builds on Linux also builds and tests the
  package there.
- DocC: getting started, display, rendering and export, errors and caching,
  security and limits, and syntax guides for the engine's language.

## Repository

README with badges, gallery, installation, usage, performance, security,
related projects and licence; `CHANGELOG.md` with breaking changes called out;
`CONTRIBUTING.md`, `CODE_OF_CONDUCT.md` (Contributor Covenant 2.1),
`SECURITY.md`, `SUPPORT.md`, `RELEASING.md`, `CITATION.cff`, `.editorconfig`,
`.spi.yml`, `.github/CODEOWNERS`, issue forms with contact links, a pull
request checklist and Dependabot for GitHub Actions.

## Wrapping another engine

1. Pick the host from the table above, and the formats the engine produces.
   Check that the input is data or a description language, never code.
2. Copy the closest existing package: Swift-ECharts or Swift-Vega-Lite for a
   JavaScriptCore engine, Swift-PlantUML or Swift-AntV for one that needs a
   DOM prelude, Swift-Mermaid for WebKit, Swift-GraphViz for native Rust.
3. Implement the public API, errors, artwork and SwiftUI view above.
4. Add `update-upstream.sh`, `Upstream.json`, licences, tests, benchmark, CI
   and DocC.
5. Add the package to the related projects of the others, and to the tables
   in this document.
