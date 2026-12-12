# Spike results (S1–S5)

Run on 12 December 2026 with `@plantuml/core` 1.2026.10 (npm integrity
checked), Node 22 (`vm` with code generation from strings and WebAssembly
off), and Bun 1.4.4, which runs on JavaScriptCore. Text was measured with a
crude stand-in for CoreText. Anything that depends on font metrics still has
to be confirmed with CoreText on macOS.

The harness is in [`Spikes/S1-S5`](../Spikes/S1-S5). To reproduce the runs:

```sh
Spikes/S1-S5/setup.sh --reference
SERVE_BUNDLED=1 node Spikes/S1-S5/run.mjs Spikes/S1-S5/diagrams/*.puml
```

## Summary

| # | Question | Result |
| --- | --- | --- |
| S1 | Does `plantuml.js` run in JavaScriptCore with a minimal DOM? | **Pass.** All tested diagram types render. Output is byte-identical between Node and JavaScriptCore |
| S2 | Does PlantUML's Svek read graphviz-pure's SVG? | **Pass.** Byte-identical to the Viz.js (Graphviz 14.1.1) reference for class, component, state, use-case, deployment, object and legacy activity diagrams |
| S3 | Which `href` and `<image>` forms appear? | `data:image/png;base64` for bitmap sprites, `<a href>` for `[[links]]`, nothing else |
| S4 | Are errors structured? | Partly. Errors arrive as an error image that contains `[From textarea (line N) ]` and a message. Both can be read reliably |
| S5 | Do preprocessor loops and recursion stop? | **Pass.** PlantUML's own limits stop `!while 1` ("Infinite loop?") and unbounded recursion ("Fatal parsing error") in about 120 ms |

## S1: JavaScriptCore with a minimal DOM

`prelude.js` (about 200 lines) provides what the engine uses:

- `document` with `createElementNS`, `createElement`, `importNode`,
  `getElementById`, `head` and `body`.
- Elements with attributes, children and `textContent`.
- `getBBox` for `<text>`.
- A canvas 2D context with `measureText`, `createImageData`, `putImageData` and
  `toDataURL("image/png")`. The PNG encoder is a deterministic, uncompressed one.
- `XMLSerializer` and processing instructions.
- Host-drained `setTimeout`, a seeded `Math.random`, a fixed `Date`, and a
  `console` that collects messages.
- `<script>` elements that never load anything.

Text widths come from one host function, `__measureText(font, text)`.

The npm module ends with a single `export{C as render,D as renderToString};`.
`setup.sh` turns it into a classic script after checking the npm integrity.
That is the only change, and it is checked mechanically.

Rendered: sequence, activity, mind map, Gantt, JSON, class, component, state,
use case, deployment, object, legacy activity, themes, sprites, OpenIconic
icons and emoji.

Timings in Node and Bun (JavaScriptCore), on a Linux container, with a crude
text measurement:

| | First render | Warm |
| --- | --- | --- |
| Sequence | 270–300 ms (includes engine start-up) | 23–38 ms |
| Mind map | 21–32 ms | 11 ms |
| Class (Graphviz through a spawned process) | 320 ms | 30–40 ms |

## S2: Graphviz from Swift-GraphViz

`PLANTUML_VIZ.instance().renderString(dot, {engine})` is called
synchronously. The spike answers it with a CLI built from Swift-GraphViz's own
`render.rs` and `validate.rs`, which is the bridge's exact pipeline: attribute
policy, global transparent background, prolog stripping and output check.

- The bridge accepts every DOT that PlantUML generated. PlantUML's DOT is
  purely geometric: empty labels, colours used as node IDs, and HTML labels
  that are only fixed-size boxes. User text never reaches Graphviz.
- So the "generated DOT" entry point in the plan (D5) is **not needed**.
  Swift-PlantUML can call Swift-GraphViz's public `GraphvizEngine`, which
  supports the bridge either way.
- The SVG that PlantUML builds from graphviz-pure 1.2.0 (Graphviz 16.1) is
  byte-identical to the one it builds from Viz.js 3.24 (Graphviz 14.1.1).
- Smetana, the fallback without Graphviz, gives a slightly different layout
  (4–5 % smaller SVGs) and stays unused.

## S3: Links and images in the output

| Source | Output | Handling |
| --- | --- | --- |
| Bitmap `sprite` | `<image href="data:image/png;base64,…">` | Allowed. VectorKit draws embedded PNG and refuses everything else |
| `<&icon>`, `<:emoji:>` | `<path>` elements from the bundled `openiconic.js` and `emoji.js` | Data only, served by the stdlib loader |
| `[[https://…]]` on an element | `<a href="…" xlink:href="…" target="_top">` | Rejected in Swift before the engine runs (or stripped; decision during implementation) |
| `<img:https://…>`, `<img:/etc/passwd>` | The placeholder text `[img TBD42102]` | Never loaded. Swift rejects it anyway |
| `!theme x from https://…` | An error image | Never loaded |
| `!include local.puml` | Our file loader is asked and refuses; error image | As designed |

The only elements in all outputs were `svg`, `defs`, `g`, `title`, `text`,
`rect`, `line`, `path`, `polygon`, `circle`, `ellipse`, `image` and `a`.

## S4: Errors

Syntax and include errors don't call `onError`. They produce an SVG
"error image" instead, whose text holds:

- `[From textarea (line N) ]`
- the echoed source with the failing line underlined (`text-decoration="wavy underline"`)
- a message such as `Syntax Error? (Assumed diagram type: sequence)`, ` cannot include local.puml`, ` Infinite loop?`

The engine recognises the error image, extracts the line and the message, and
throws `.parse`. Column positions aren't available. Limits such as
`maxSvgSize` do call `onError`, with a plain message.

## S5: Bounds

- `!while 1` stops with "Infinite loop?". A 3,000-iteration loop also hits
  that limit, so the limit is about 1,000 iterations.
- Unbounded `!function` recursion stops with "Fatal parsing error".
- Both take about 120 ms, and the context stays usable.
- `maxSvgSize` rejects oversized drawings with a clear message.
- `%getenv` returns nothing.
- `%date` and `%now` return the fixed date. `Date`'s local-time methods must
  also be pinned to UTC: the spike printed `GMT+0000`, which would follow the
  device's time zone.

## Consequences for the plan

- **D1 (runtime):** JavaScriptCore + Swift-GraphViz + VectorKit is confirmed.
  The WebKit fallback isn't needed.
- **D5:** dropped. Swift-PlantUML uses Swift-GraphViz's public API. It needs
  Swift-GraphViz 0.1.0, not 0.2.0.
- **Stdlib loader:** serves exactly the bundled `openiconic.js`, `emoji.js`
  (1.9 MB, Decision: bundle it or not) and `themes.js`, and refuses everything
  else.
- **Still open, on macOS:**
  - CoreText measurement with the bundled font, and the resulting layout.
  - PDF through VectorKit, including sprites.
  - Timings on iOS.
