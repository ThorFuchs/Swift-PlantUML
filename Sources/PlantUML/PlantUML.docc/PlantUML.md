# ``PlantUML``

Render PlantUML diagrams in SwiftUI or export them as SVG, vector PDF and PNG.

## Overview

Swift-PlantUML bundles [PlantUML](https://plantuml.com)'s official JavaScript
build and runs it on the device without a network, a Java runtime or WebKit.
JavaScriptCore turns a diagram into SVG, from any thread. Graph diagrams such
as class, component and state diagrams are laid out by Graphviz through
[Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz), and
[Swift-VectorKit](https://github.com/ThorFuchs/Swift-VectorKit) draws the
SVG to vector PDF. Display a diagram with ``PlantUMLView`` or use
``PlantUMLRenderer`` to obtain ``Artwork`` for export.

```swift
import PlantUML

PlantUMLView("""
    Alice -> Bob : request
    Bob --> Alice : response
    """)
```

The package supports macOS 14 and iOS 17 or later, and requires Swift 6.4
tools. It isn't affiliated with the PlantUML project.

## Topics

### Guides

- <doc:GettingStarted>
- <doc:RenderingAndExport>
- <doc:ErrorsAndCaching>
- <doc:SecurityAndLimits>

### Display and rendering

- ``PlantUMLView``
- ``SwiftUICore/View/plantUMLRenderer(_:)``
- ``PlantUMLRenderer``
- ``PlantUMLEngine``
- ``PlantUMLSVG``
- ``PlantUMLOptions``
- ``Artwork``

### Persisting artwork

- ``ArtworkKey``
- ``ArtworkStore``
- ``MemoryArtworkStore``

### Errors and diagnostics

- ``PlantUMLError``
- ``PlantUMLDiagnostic``
