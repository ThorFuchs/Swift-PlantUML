// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
@testable import PlantUML
import Testing

@MainActor @Suite(.serialized) struct Rendering {
    @Test func rendersPDFAndSVGAtTheLaidOutSize() async throws {
        let renderer = PlantUMLRenderer()
        let options = PlantUMLOptions(idPrefix: "fixed")
        let artwork = try await renderer.render(Samples.sequence.source, options: options)
        #expect(artwork.pdf.starts(with: Array("%PDF".utf8)))
        let drawing = try renderer.svg(Samples.sequence.source, options: options)
        #expect(artwork.svg == drawing.svg, "the PDF's SVG is the engine's")
        #expect(artwork.size == drawing.size && artwork.baseline == drawing.size.height)
        let page = try #require(PDFDocument(data: artwork.pdf)?.page(at: 0))
        let box = page.bounds(for: .mediaBox)
        #expect(abs(box.width - drawing.size.width) < 1 && abs(box.height - drawing.size.height) < 1)
        #expect(page.string?.contains("Web App") == true, "text is vector text in the PDF")
        #expect(artwork.engineVersion == PlantUMLRenderer.engineVersion)
        #expect(PlantUMLRenderer.engineVersion.hasPrefix("plantuml-\(PlantUMLRenderer.plantUMLVersion)+graphviz-"))
    }

    @Test func everySampleRenders() async throws {
        let renderer = PlantUMLRenderer()
        let results = try await renderer.render(batch: Samples.all.map { PlantUMLRenderer.Request($0.source) })
        for (sample, result) in zip(Samples.all, results) {
            let artwork = try result.get()
            #expect(artwork.page != nil, "\(sample.name)")
        }
    }

    @Test func resultsAreCachedAndStored() async throws {
        let store = MemoryArtworkStore()
        let renderer = PlantUMLRenderer(store: store)
        let first = try await renderer.render(Samples.state.source)
        #expect(try await renderer.render(Samples.state.source) === first)
        #expect(try renderer.cached(Samples.state.source)?.get() === first)
        let key = try PlantUMLRenderer.artworkKey(Samples.state.source)
        #expect(await store.artwork(for: key) === first)
        renderer.reset()
        #expect(renderer.cached(Samples.state.source) == nil)
        #expect(try await renderer.render(Samples.state.source) === first, "the store keeps artwork across a reset")
        let other = PlantUMLRenderer(store: store)
        #expect(try await other.render(Samples.state.source) === first, "renderers that share a store share artwork")
    }

    @Test func batchKeepsOrderAndIsolatesFailures() async throws {
        let renderer = PlantUMLRenderer()
        let invalid = "@startuml\nA -> B\nthis is not ->-> plantuml\n@enduml"
        let results = try await renderer.render(batch: [
            PlantUMLRenderer.Request(Samples.mindmap.source),
            PlantUMLRenderer.Request(invalid),
            PlantUMLRenderer.Request("!include x.puml"),
            PlantUMLRenderer.Request(Samples.mindmap.source, options: PlantUMLOptions(idPrefix: "1x")),
            PlantUMLRenderer.Request(Samples.json.source, options: PlantUMLOptions(dark: true)),
        ])
        #expect(results.count == 5)
        #expect(try results[0].get().svg.contains("PlantUML"))
        if case .failure(.parse(let diagnostic)) = results[1] { #expect(diagnostic.line == 3) } else { Issue.record("expected a syntax error") }
        if case .failure(.parse(let diagnostic)) = results[2] { #expect(diagnostic.line == 1 && diagnostic.column == 1) } else { Issue.record("expected a rejected include") }
        if case .failure(.invalidOptions) = results[3] {} else { Issue.record("expected invalidOptions") }
        #expect(try results[4].get().page != nil)
        #expect(try await renderer.render(batch: []).isEmpty)
        // Diagrams the engine rejects are cached; those rejected before it are checked again, which is cheap.
        if case .failure(PlantUMLError.parse)? = renderer.cached(invalid) {} else { Issue.record("rejected diagrams are cached") }
        #expect(renderer.cached("!include x.puml") == nil)
    }

    @Test func darkModeChangesTheDrawing() async throws {
        let renderer = PlantUMLRenderer()
        let light = try await renderer.render(Samples.sequence.source)
        let dark = try await renderer.render(Samples.sequence.source, options: PlantUMLOptions(dark: true))
        #expect(light.svg != dark.svg)
    }

    @Test func prewarmThenRender() async throws {
        let renderer = PlantUMLRenderer(engine: PlantUMLEngine())
        await renderer.prewarm()
        await renderer.prewarm()
        _ = try await renderer.render(Samples.activity.source)
    }

    @Test func tooLongSourceIsRejected() async {
        let renderer = PlantUMLRenderer()
        let source = String(repeating: "A -> B\n", count: PlantUMLRenderer.maximumSourceLength / 7 + 1)
        await #expect(throws: PlantUMLError.tooLong) { try await renderer.render(source) }
    }

    @Test func cancellationIsPreserved() async throws {
        let renderer = PlantUMLRenderer()
        let task = Task { @MainActor in try await renderer.render(Samples.component.source) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func pngAndCodable() async throws {
        let artwork = try await PlantUMLRenderer.shared.render(Samples.classDiagram.source)
        let png = try artwork.png(scale: 2)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == Int((artwork.size.width * 2).rounded(.up)))
        #expect(abs((properties[kCGImagePropertyDPIWidth] as? Double ?? 0) - 144) < 0.5)
        for scale in [0, -1, CGFloat.nan, 10_000] {
            do {
                _ = try artwork.png(scale: scale)
                Issue.record("accepted scale \(scale)")
            } catch PlantUMLError.invalidOptions {}
        }
        let decoded = try JSONDecoder().decode(Artwork.self, from: JSONEncoder().encode(artwork))
        #expect(decoded.svg == artwork.svg && decoded.pdf == artwork.pdf && decoded.size == artwork.size)
    }

    @Test func optionsAndKeys() throws {
        #expect(PlantUMLOptions.isValidIDPrefix("a-1_b"))
        #expect(!PlantUMLOptions.isValidIDPrefix("1a") && !PlantUMLOptions.isValidIDPrefix("") && !PlantUMLOptions.isValidIDPrefix("a b"))
        let key = try PlantUMLRenderer.artworkKey("A -> B")
        #expect(key.idPrefix.hasPrefix("plantuml-") && key.digest.count == 64)
        #expect(try PlantUMLRenderer.artworkKey("A -> B", options: PlantUMLOptions(dark: true)) != key)
        #expect(key.engineVersion == PlantUMLRenderer.engineVersion)
        #expect(throws: PlantUMLError.self) { try PlantUMLRenderer.artworkKey("A -> B", options: PlantUMLOptions(idPrefix: "no space")) }
    }
}

/// Prints cold and warm render times when `SWIFT_PLANTUML_BENCHMARK` is set.
@MainActor @Suite(.serialized) struct RenderBenchmark {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_PLANTUML_BENCHMARK"] != nil))
    func measureColdAndWarmRendering() async throws {
        let clock = ContinuousClock()
        func milliseconds(_ duration: Duration) -> String {
            String(format: "%.1f ms", Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15)
        }
        var lines: [String] = []
        let engine = PlantUMLEngine()
        var start = clock.now
        _ = try engine.svg(Samples.sequence.source)
        lines.append("cold SVG (JavaScriptCore context + PlantUML + sequence diagram): \(milliseconds(start.duration(to: clock.now)))")
        for sample in Samples.all {
            start = clock.now
            _ = try engine.svg(sample.source, options: PlantUMLOptions(dark: true))
            lines.append("warm SVG, \(sample.name): \(milliseconds(start.duration(to: clock.now)))")
        }
        let drawing = try engine.svg(Samples.classDiagram.source)
        start = clock.now
        _ = try drawing.pdf()
        lines.append("PDF of the class diagram (VectorKit): \(milliseconds(start.duration(to: clock.now)))")
        let renderer = PlantUMLRenderer(engine: PlantUMLEngine())
        start = clock.now
        await renderer.prewarm()
        lines.append("prewarm(): \(milliseconds(start.duration(to: clock.now)))")
        start = clock.now
        _ = try await renderer.render(batch: Samples.all.map { PlantUMLRenderer.Request($0.source) })
        lines.append("warm batch of \(Samples.all.count) diagrams (SVG + PDF): \(milliseconds(start.duration(to: clock.now)))")
        start = clock.now
        _ = try await renderer.render(batch: Samples.all.map { PlantUMLRenderer.Request($0.source) })
        lines.append("cache hits for \(Samples.all.count) diagrams: \(milliseconds(start.duration(to: clock.now)))")
        print("SWIFT_PLANTUML_BENCHMARK\n" + lines.joined(separator: "\n"))
    }
}
