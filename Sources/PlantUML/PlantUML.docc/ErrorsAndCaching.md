# Errors and caching

Understand failures, positions and the caches.

## Errors

Renders throw ``PlantUMLError``:

- ``PlantUMLError/parse(_:)``: PlantUML reported a syntax error, or the source
  includes a file or URL, loads JSON or an image, names an unsupported diagram
  type, contains two diagrams, uses a construct that crashes the engine (see
  <doc:SecurityAndLimits>), or draws larger than
  ``PlantUMLOptions/maximumDimension``.
- ``PlantUMLError/tooLong``: the source exceeds ``PlantUMLRenderer/maximumSourceLength``.
- ``PlantUMLError/invalidOptions(_:)``: an invalid ID prefix or PNG scale.
- ``PlantUMLError/engine(_:)``: JavaScriptCore, Graphviz or VectorKit failed.

PlantUML's syntax errors carry the line in ``PlantUMLDiagnostic/line``.
Rejected includes, URLs, images, unsupported diagram types and constructs
that crash the engine also carry the column.

```swift
import PlantUML

func explain(_ source: String) -> String {
    do {
        _ = try PlantUMLEngine.shared.svg(source)
        return "OK"
    } catch PlantUMLError.parse(let diagnostic) {
        return diagnostic.description
    } catch {
        return "Rendering failed: \(error)"
    }
}
```

## Caching

Each ``PlantUMLRenderer`` keeps a bounded in-memory cache of artwork and
parse errors, keyed by the exact source bytes and options; read it with
``PlantUMLRenderer/cached(_:options:)``. Engine failures and invalid options
aren't cached. Before rendering, the renderer asks its ``ArtworkStore`` with
the ``ArtworkKey`` and saves new artwork there. Implement the protocol to keep
artwork on disk, using ``ArtworkKey/digest`` as the file name.
``PlantUMLRenderer/reset()`` empties the in-memory cache but not the store.
