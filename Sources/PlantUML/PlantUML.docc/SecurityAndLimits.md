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

Chronology, files, board, Git, HCL, wire, flow, BPM, def and explain diagrams
are newer than the bundled PlantUML release. They're rejected with
``PlantUMLError/parse(_:)`` at their `@start…` line, and the message suggests
a type to use instead. Network and packet diagrams need their own markers:
`nwdiag {` or `packetdiag {` inside `@startuml` is rejected with a pointer to
`@startnwdiag` or `@startpacketdiag`.

## Constructs that crash the engine

The bundled engine crashes on two constructs. The package reports them as
``PlantUMLError/parse(_:)`` at the line that causes them:

- A horizontal rule (`----`, `====`, `....` or a titled rule such as
  `== Title ==`) in a `@startcreole` diagram. Rules in notes and legends work.
- A colour set inside a `<style>` `@media` block (`@media dark` or
  `@media (prefers-color-scheme: dark)`) without a light value for the same
  element and property outside the block.

After a crash the engine starts the next render in a fresh JavaScript
context: the `@media` crash leaves PlantUML's state changed, and later
diagrams would be laid out differently.
