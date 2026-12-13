# Security and limits

What a diagram can and can't do, and the bounds on its work.

## Data, not code

PlantUML's language has a preprocessor, but nothing in a diagram can reach
outside it:

- **No files or network.** `!include`, `!includeurl`, `!includesub`, `!import`,
  `!theme … from`, `%load_json` and `<img:…>` are rejected before the engine
  runs, with their line and column. The engine's own loaders refuse every
  file, and its standard library is limited to the bundled themes, OpenIconic
  icons and emoji, which are data.
- **No links or scripts in the output.** Links (`[[…]]`) are removed. The SVG
  is checked to contain only drawing elements, without event handlers or
  references outside itself; bitmap sprites are embedded PNG.
- **No environment or clock.** `%getenv` returns nothing and `%date` returns a
  fixed date, so output doesn't depend on the device.
- **No WebKit.** The engine runs in JavaScriptCore without a DOM; a small
  bundled script provides the drawing surface PlantUML needs.

The SVG isn't a sanitization boundary for HTML. Apply your own policy before
embedding it in a web page.

## Limits

- Sources longer than ``PlantUMLRenderer/maximumSourceLength`` characters are rejected.
- PlantUML stops preprocessor loops after about 1,000 iterations and stops
  runaway recursion.
- Drawings larger than ``PlantUMLOptions/maximumDimension`` points are rejected.
- Graphviz layouts are bounded by Swift-GraphViz's node, edge and size limits.
- Each render has a deadline, ``PlantUMLEngine/timeout`` (10 seconds by
  default). JavaScriptCore can't stop a running script, so a render that
  misses it is abandoned: the caller gets ``PlantUMLError/engine(_:)`` at once,
  the engine continues with a fresh JavaScript context, and the abandoned
  render finishes in the background and is discarded. Sequence diagrams with
  hundreds of participants are the usual cause.

## Unsupported diagram types

Ditaa, LaTeX and math diagrams aren't part of PlantUML's MIT build. DOT
diagrams belong to Swift-GraphViz. The standard library (C4, AWS and other
icon sets) isn't bundled, so `!include <…>` is rejected.
