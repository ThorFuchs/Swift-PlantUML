# Rendering and export

Produce SVG off the main actor, and PDF and PNG with the bundled fonts.

## SVG from any thread

``PlantUMLEngine`` is `Sendable` and serializes its calls, so
``PlantUMLEngine/svg(_:options:)`` can run in any task. The result,
``PlantUMLSVG``, has the SVG and its size in points.

```swift
import PlantUML

func drawings(of sources: [String]) async throws -> [PlantUMLSVG] {
    try await Task.detached {
        try sources.map { try PlantUMLEngine.shared.svg($0) }
    }.value
}
```

## The notebook look

Set ``PlantUMLOptions/look`` to `.notebook` for wavering lines and hatched areas on the
same layout:

```swift
var options = PlantUMLOptions()
options.look = .notebook
```

Text is measured and drawn in Noteworthy, the handwriting font of the system,
instead of the bundled one; monospaced text stays monospaced. Where the system doesn't have the font, the
bundled font stays. Areas stay plain where hatching would harm reading, such as
under light text. The lines come from rough.js in Swift-DiagramKit.

## PDF and PNG

``PlantUMLSVG/pdf(renderer:)`` and ``PlantUMLSVG/png(scale:renderer:)`` draw
the SVG with Swift-VectorKit. They use the bundled Liberation fonts, the same
fonts that measured the text for PlantUML's layout, so text fits its boxes.
Symbols that Liberation lacks, such as ☑, ★ and ⇒, come from the bundled
DejaVu Sans. PlantUML's sign for a JSON or YAML `null` is drawn as ∅.
``Artwork`` holds the same PDF, and ``Artwork/png(scale:)`` rasterizes it.

The SVG names Liberation Sans and Liberation Mono. To show the SVG elsewhere
with the same metrics, install those fonts there; otherwise prefer the PDF.

## Determinism

The same source and ``PlantUMLOptions`` give byte-identical SVG for a given
``PlantUMLRenderer/engineVersion``, on every device: the clock is fixed,
randomness is seeded, the fonts are bundled, and IDs are prefixed with
``PlantUMLOptions/idPrefix`` or a prefix derived from the source.
