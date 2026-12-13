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
- An example catalogue in `Examples/Catalog`: 72 original examples covering
  24 diagram types in three tiers (simple, advanced, showcase), described by
  `catalog.json` and rendered by the Swift tests and the Node engine test.
