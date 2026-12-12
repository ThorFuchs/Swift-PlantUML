# Engine package contract

Swift-Mermaid, Swift-KaTeX, Swift-ECharts and Swift-Vega-Lite wrap a JavaScript rendering
engine in a Swift package with the same architecture, API shape, output formats
and project setup. This document is the contract both follow, and the checklist for
wrapping another engine. It is identical in every engine repository; change it
in all of them together.

## Architecture

An engine package bundles one pinned upstream engine and runs it locally,
offline, in the host that the engine needs:

| Host | Use when the engine | Isolation | Example |
| --- | --- | --- | --- |
| WebKit (`WKWebView`, offscreen) | needs the DOM, layout, fonts or text measurement | main actor; JavaScript runs in WebKit's separate WebContent process | Mermaid, KaTeX artwork |
| JavaScriptCore (`JSContext`) | produces strings without a DOM | any thread, behind a lock | KaTeX HTML and MathML, ECharts and Vega-Lite SVG |
| WebAssembly in WebKit | is written in C, Rust or Go | as WebKit | Graphviz, D2, Pikchr |

Artwork always comes from WebKit, which draws vector PDF. String outputs that
need no layout should come from JavaScriptCore so they work off the main actor.

An engine that can produce SVG without a DOM uses both hosts (the hybrid
pattern, as in Swift-ECharts and Swift-Vega-Lite): JavaScriptCore makes the SVG off the main actor,
and WebKit only shows that SVG and draws it to PDF. The SVG in `Artwork` is
then the same string that the nonisolated `svg(_:options:)` returns.

### JavaScriptCore contexts

- Shims for globals the engine expects but JavaScriptCore lacks (`console`,
  timers, `requestAnimationFrame`) are defined in the package's own script,
  which loads before the engine. They never schedule work.
- The host may give the engine Swift functions, such as CoreText text
  measurement for layout. Such a bridge is pure, deterministic and safe to call
  from any thread, and never touches the network or the file system.
- One long-lived context per engine object, created on first use and guarded
  by a lock.

## Shared WebKit host

`Sources/<Module>/WebRenderHost.swift` is the same file in every engine
package. It loads one bundled page, blocks HTTP and HTTPS with a content rule,
rejects navigation away from the page, passes input only as
`callAsyncJavaScript` arguments, serializes work in FIFO order with a queue
deadline, bounds every WebKit operation with its own deadline, discards the
page after a timeout or a WebContent crash, and can unload the page when idle.

`WebRenderHost.swift` SHA-256: `6ff39ed1b7bc6781a5a3f4f37c44bbcf6d6355de3360e76b34ba48ad6f769652`

A test in each package checks this checksum. To change the host, change it in
every package, then update the checksum here and in every copy of this document.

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
a `Sendable` engine class (`KaTeXEngine`, `EChartsEngine`, `VegaLiteEngine`).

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

| Format | Mermaid | KaTeX | ECharts | Vega-Lite | Source |
| --- | --- | --- | --- | --- | --- |
| PDF | ✓ | ✓ | ✓ | ✓ | WebKit |
| PNG | ✓ | ✓ | ✓ | ✓ | rasterized PDF |
| SVG | ✓ | – | ✓ | ✓ | the engine (ECharts and Vega-Lite in JavaScriptCore); KaTeX has no SVG output |
| HTML | – | ✓ | – | – | JavaScriptCore, with the stylesheet and fonts |
| MathML | – | ✓ | – | – | JavaScriptCore |

Offer every format the engine produces natively, plus PDF and PNG. Don't
convert between vector formats in Swift; Apple platforms have no PDF-to-SVG
or HTML-to-SVG conversion.

## SwiftUI

- A view type that renders asynchronously, shows a progress indicator, falls
  back to the source with a short reason on failure, offers **Show Source** and
  **Copy Source**, and exposes the source to VoiceOver.
- The renderer comes from an environment modifier (`.mermaidRenderer(_:)`,
  `.mathRenderer(_:)`, `.echartsRenderer(_:)`, `.vegaLiteRenderer(_:)`) and defaults to `shared`.
- The view never upscales unless asked, keeps the aspect ratio, and re-renders
  only when its inputs change. Cached results appear without a progress state.

## Concurrency

- WebKit renderers are `@MainActor`. Only coordination runs there: JavaScript,
  layout and PDF creation run in WebKit's WebContent process.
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
  JavaScript and a loader that refuses every request). Source can't change
  security settings or limits.
- No network: a content rule blocks HTTP and HTTPS, and the page's Content
  Security Policy allows only bundled resources.
- Values copied into stylesheets or markup are validated in Swift first.
- Output isn't a sanitization boundary; the documentation says so.

## Upstream and licences

- `Scripts/update-upstream.sh <version>` installs an exact npm version,
  verifies its registry integrity and records file checksums in `Upstream.json`.
  The bundled engine is never edited by hand. A new upstream version is
  adopted after it has been public for two weeks.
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
  iOS Simulator tests and a visionOS build; a Linux job checks scripts and
  manifests.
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
2. Copy the shared host, the page skeleton (`render.html` with a strict
   Content Security Policy) and the project files from an existing package.
3. Implement the public API, errors, artwork and SwiftUI view above.
4. Add `update-upstream.sh`, `Upstream.json`, licences, tests, benchmark, CI
   and DocC.
5. Add the package to the related projects of the others, and its column to
   the format table in this document.
