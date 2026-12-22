# Getting started

Add the package, show a diagram, and export it.

## Add the package

In `Package.swift`:

```
.package(url: "https://github.com/ThorFuchs/Swift-PlantUML.git", from: "0.2.1"),
```

Then add the product `PlantUML` to your target. Swift Package Manager also
resolves Swift-GraphViz and Swift-VectorKit, and downloads their prebuilt
bridges; no Rust or Java toolchain is needed.

## Show and export a diagram

``PlantUMLView`` renders asynchronously and follows the color scheme with
PlantUML's dark mode. ``PlantUMLRenderer`` returns ``Artwork`` with SVG, a
vector PDF and PNG export. A source without an `@start…` line is a UML diagram.

```swift
import PlantUML
import SwiftUI

struct SequenceView: View {
    let source = """
        @startuml
        Alice -> Bob : request
        Bob --> Alice : response
        @enduml
        """

    var body: some View {
        PlantUMLView(source)
            .task { await PlantUMLRenderer.shared.prewarm() }
    }

    func export() async throws -> (svg: String, pdf: Data, png: Data) {
        let artwork = try await PlantUMLRenderer.shared.render(source)
        return (artwork.svg, artwork.pdf, try artwork.png(scale: 2))
    }
}
```

Call ``PlantUMLRenderer/prewarm()`` early: loading PlantUML takes a few
hundred milliseconds, while a warm render takes tens of milliseconds.
