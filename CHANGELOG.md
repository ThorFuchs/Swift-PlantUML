# Changelog

## Unreleased (0.1.0)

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
  crash the next render starts in a fresh JavaScript context, because the
  crash can leave PlantUML's layout state changed.
- `Documentation/KNOWN-UPSTREAM-ISSUES.md` lists PlantUML bugs that affect the
  package and the workarounds the example catalogue uses.
- An example catalogue in `Examples/Catalog`: 72 original examples covering
  24 diagram types in three tiers (simple, advanced, showcase), described by
  `catalog.json` and rendered by the Swift tests and the Node engine test.
