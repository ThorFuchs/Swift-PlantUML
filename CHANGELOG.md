# Changelog

## 0.3.0 (2026-12-26)

- `PlantUMLOptions.look = .notebook` draws diagrams as in a notebook: wavering lines
  and hatched areas on the same layout, with text in the system's handwriting
  font, Noteworthy instead of Liberation Sans. The lines come from
  rough.js in Swift-DiagramKit (`WebNotebook`). The default, `.normal`, draws
  as before, with the same SVG, IDs and cache keys.

## 0.2.1 (2026-12-22)

- Symbols that the Liberation fonts lack are drawn in PDF and PNG instead of
  empty boxes: ☑ and ☐ for JSON and YAML booleans, ★, ✓, ⇒, ∅ and other
  arrows, mathematical signs and dingbats. They come from a bundled subset of
  DejaVu Sans 2.37, which also measures them. `null` in JSON and YAML diagrams
  is drawn as ∅. `ArtworkKey.currentRevision` is 3.
- The example catalogue grows from 72 to 98 diagrams. After its three tiers a
  type can list variations, entries without a `tier` key; 26 of them cover
  further syntax of the PlantUML documentation, all original.

## 0.2.0 (2026-12-19)

- The fixed clock, seeded randomness, timers, the DOM, text measurement and
  PNG sprites come from `runtime.js`, `dom.js` and `canvas.js` in
  [Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit) 0.3.0
  (`DiagramKitWeb`), shared with the other JavaScriptCore engines, instead of
  this package's own copies in `prelude.js`, which only installs them. Timers
  now run on a virtual clock that each render resets, and `fetch` and
  `XMLHttpRequest` are removed from the context.
- The SVG draws the same: inline `style` attributes are now written as
  `white-space:pre` after an element's other attributes.
  `ArtworkKey.currentRevision` is 2, so stored artwork is drawn again.
- The Node engine test loads those scripts from the Swift-DiagramKit
  checkout, or from the folder `DIAGRAMKIT_WEB` names.

## 0.1.0 (2026-12-14)

- Requires macOS 15 and iOS 18 or later, the platform floor shared by every
  package in the engine portfolio.
- `PlantUMLRenderer`, `PlantUMLView` and `PlantUMLEngine` render PlantUML
  diagrams to SVG, vector PDF and PNG, offline, without WebKit or Java:
  PlantUML 1.2026.10's official JavaScript build runs in JavaScriptCore,
  Graphviz from Swift-GraphViz lays out graph diagrams, and Swift-VectorKit
  draws the PDF.
- Text is measured and drawn with the bundled Liberation Sans and Liberation
  Mono fonts, so layout and output agree on every device.
- Includes, URLs, JSON loading and images are rejected with their position;
  links are removed and the SVG is checked to contain only drawing elements.
- Output is deterministic: fixed clock, seeded randomness, prefixed IDs.
- Each render has a deadline (`PlantUMLEngine.timeout`, 10 seconds by
  default); the engine runs on its own thread with a large stack, so deep
  layouts don't depend on the calling thread.
- Syntax errors carry their line; caching, an `ArtworkStore`, batches and a
  SwiftUI view follow the engine package contract.
- Diagram types the bundled PlantUML can't draw (chronology, files, board,
  Git, HCL, wire, flow, BPM, def, explain, Ditaa) and `nwdiag {` or
  `packetdiag {` inside `@startuml` are rejected with `PlantUMLError.parse` at
  their line, naming what to use instead, rather than rendering PlantUML's
  "Diagram not supported" page as a drawing or failing with an engine error.
- Engine crashes on Creole horizontal rules (`----` in `@startcreole`) and on
  colours set only inside a `<style>` `@media` block are reported as
  `PlantUMLError.parse` at the offending line, with a fix. After an engine
  crash, crash image or JavaScript exception the next render starts in a fresh
  JavaScript context; the context is dropped before another render can use it.
- Renders don't depend on earlier renders: PlantUML tries the diagram type
  that read the previous diagram first for sources of ten lines or more, so a
  sequence of ten or more messages became a description diagram, laid out by
  Graphviz, after a class or component diagram. The engine now resets that
  memory between renders.
- Drawings over `PlantUMLOptions.maximumDimension` fail with one message,
  "The diagram is too large: it is larger than 16384 points", whether
  PlantUML, Graphviz or the output check finds them.
- A render that waits behind one that misses its deadline moves to the fresh
  JavaScript context instead of waiting for the abandoned one, and a render
  whose caller already gave up no longer starts.
- `Documentation/KNOWN-UPSTREAM-ISSUES.md` lists PlantUML bugs that affect the
  package and the workarounds the example catalogue uses.
- An example catalogue in `Examples/Catalog`: 72 original examples covering
  24 diagram types in three tiers (simple, advanced, showcase), described by
  `catalog.json` and rendered by the Swift tests and the Node engine test.
