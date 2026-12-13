// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import PlantUML

@Suite("Engine")
struct EngineTests {
    let engine = PlantUMLEngine.shared

    @Test("Every sample renders to a checked SVG", arguments: Samples.all)
    func samplesRender(sample: Samples.Sample) throws {
        let drawing = try engine.svg(sample.source)
        #expect(drawing.svg.hasPrefix("<svg"))
        #expect(drawing.size.width > 10 && drawing.size.height > 10)
        #expect(!drawing.svg.contains("<a "))
        #expect(!drawing.svg.contains("plantuml-src"))
        #expect(!drawing.svg.contains(#"font-family="sans-serif""#))
    }

    @Test("Graph diagrams are laid out by Graphviz")
    func graphviz() throws {
        let drawing = try engine.svg(Samples.classDiagram.source)
        // Smetana would log its fallback and lay out differently; Graphviz draws the class boxes.
        #expect(drawing.svg.contains("<rect"))
        #expect(drawing.svg.contains("Renderer"))
        #expect(drawing.size.width > 50)
    }

    @Test("Output is deterministic and independent of earlier renders")
    func determinism() throws {
        let first = try engine.svg(Samples.sequence.source)
        _ = try engine.svg(Samples.gantt.source)
        let fresh = try PlantUMLEngine().svg(Samples.sequence.source)
        #expect(first == fresh)
        #expect(try engine.svg(Samples.sequence.source) == first)
    }

    @Test("A source without @start is a UML diagram, and errors name its own lines")
    func wrapping() throws {
        let drawing = try engine.svg("Alice -> Bob : hello")
        #expect(drawing.svg.contains("Alice"))
        #expect(throws: PlantUMLError.self) { try engine.svg("Alice -> Bob\nthis is not ->-> plantuml") }
        do {
            _ = try engine.svg("Alice -> Bob\nthis is not ->-> plantuml")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == 2)
            #expect(!diagnostic.message.isEmpty)
        }
    }

    @Test("Syntax errors carry the line")
    func syntaxError() throws {
        do {
            _ = try engine.svg("@startuml\nAlice -> Bob\nthis is not ->-> plantuml\n@enduml")
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == 3)
        }
    }

    @Test("Includes, URLs, images and JSON loading are rejected with a position", arguments: [
        ("@startuml\n!include common.puml\n@enduml", 2, 1),
        ("@startuml\n  !includeurl https://example.com/x.puml\n@enduml", 2, 3),
        ("@startuml\n!include <C4/C4_Context>\n@enduml", 2, 1),
        ("@startuml\n!theme cerulean from https://example.com\n@enduml", 2, 17),
        ("@startuml\nAlice -> Bob : <img:https://example.com/a.png>\n@enduml", 2, 16),
        ("@startuml\n!$data = %load_json(\"a.json\")\n@enduml", 2, 10),
        ("@startuml\nA -> B\n@enduml\n@startuml\nC -> D\n@enduml", 4, 1),
        ("@startditaa\n+--+\n@endditaa", 1, 1),
    ])
    func rejected(source: String, line: Int, column: Int) throws {
        do {
            _ = try engine.svg(source)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == line)
            #expect(diagnostic.column == column)
        }
    }

    @Test("Links are removed and IDs are prefixed")
    func linksAndIDs() throws {
        let drawing = try engine.svg("class A [[https://example.com/a]]\nA --> B", options: PlantUMLOptions(idPrefix: "d1-"))
        #expect(!drawing.svg.contains("example.com"))
        let ids = drawing.svg.matches(of: /\sid="([^"]*)"/).map { String($0.output.1) }
        #expect(!ids.isEmpty)
        #expect(ids.allSatisfy { $0.hasPrefix("d1-") })
    }

    @Test("Sprites become embedded PNG, icons and emoji become paths")
    func spritesAndIcons() throws {
        let drawing = try engine.svg(Samples.sprites.source)
        #expect(drawing.svg.contains(#"href="data:image/png;base64,iVBORw0KGgo"#))
        #expect(drawing.svg.contains("<path"))
    }

    @Test("Bundled themes apply")
    func theme() throws {
        let plain = try engine.svg("Alice -> Bob")
        let themed = try engine.svg("!theme cerulean\nAlice -> Bob")
        #expect(plain.svg != themed.svg)
    }

    @Test("Runaway loops and recursion stop with an error")
    func loops() {
        #expect(throws: PlantUMLError.self) { try engine.svg("!while 1\n!endwhile\nA -> B") }
        #expect(throws: PlantUMLError.self) { try engine.svg("!function $f($x)\n!return $f($x + 1)\n!endfunction\nA -> B : $f(1)") }
    }

    @Test("Oversized drawings are rejected")
    func tooLarge() {
        // Two participants and a thousand messages: fast, but far taller than the limit.
        let tall = (0..<1_000).map { "Alice -> Bob : message \($0)" }.joined(separator: "\n")
        do {
            _ = try engine.svg(tall)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.message.contains("too large"), "\(diagnostic)")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test("A render that misses its deadline fails at once, and the engine keeps working")
    func deadline() throws {
        // Hundreds of sequence participants take PlantUML minutes to lay out, in one script call.
        let slow = (0..<300).map { "A\($0) -> B\($0)" }.joined(separator: "\n")
        let engine = PlantUMLEngine(timeout: .seconds(5))
        // Loading PlantUML takes about a second, longer under parallel tests; load it outside the deadline.
        engine.prewarm()
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try engine.svg(slow)
            Issue.record("expected a timeout")
        } catch PlantUMLError.engine(let message) {
            #expect(message.contains("longer than"), "\(message)")
        }
        #expect(start.duration(to: clock.now) < .seconds(8))
        // The engine continues with a fresh context; load it again outside the deadline.
        engine.prewarm()
        let drawing = try engine.svg("Alice -> Bob : after the timeout")
        #expect(drawing.svg.contains("after the timeout"))
    }

    @Test("The date is fixed and the environment is empty")
    func fixedClock() throws {
        let drawing = try engine.svg(#"Alice -> Bob : %date("yyyy") [%getenv("HOME")]"#)
        #expect(drawing.svg.contains("2000"))
        #expect(drawing.svg.contains("[]"))
    }

    @Test("Text is measured with the bundled fonts")
    func measurement() {
        let regular = TextMeasurer.metrics(of: "Hello", font: "normal 14px sans-serif")
        let bold = TextMeasurer.metrics(of: "Hello", font: "bold 14px sans-serif")
        let mono = TextMeasurer.metrics(of: "Hello", font: "normal 14px monospace")
        #expect(regular[0] > 20 && regular[0] < 60)
        #expect(bold[0] > regular[0])
        #expect(abs(mono[0] - 5 * 14 * 0.6) < 1)
        #expect(regular[3] > 10 && regular[4] > 2)
        let parsed = TextMeasurer.parse("italic bold 13px \"Helvetica Neue\", Arial")
        #expect(parsed.size == 13 && parsed.bold && parsed.italic)
        #expect(parsed.family == "Helvetica Neue")
    }

    @Test("Fonts resolve to the bundled families")
    func fontFamilies() {
        #expect(PlantUMLFonts.resolvedFamily("SansSerif") == "Liberation Sans")
        #expect(PlantUMLFonts.resolvedFamily("Helvetica Neue") == "Liberation Sans")
        #expect(PlantUMLFonts.resolvedFamily("monospace") == "Liberation Mono")
        #expect(PlantUMLFonts.resolvedFamily("Courier New") == "Liberation Mono")
        #expect(PlantUMLFonts.data.count == PlantUMLFonts.Face.allCases.count)
    }

    @Test("PDF and PNG come from VectorKit with the bundled fonts")
    func vectorOutput() throws {
        let drawing = try engine.svg(Samples.sprites.source)
        let pdf = try drawing.pdf()
        #expect(pdf.data.starts(with: Array("%PDF".utf8)))
        #expect(abs(pdf.size.width - drawing.size.width) < 0.5)
        let png = try drawing.png(scale: 2)
        #expect(abs(png.pixelWidth - Int(drawing.size.width * 2)) <= 1)
    }
}

@Suite("Output check")
struct InspectionTests {
    @Test("Scripts, handlers and external references are refused", arguments: [
        #"<svg width="10" height="10"><script>alert(1)</script></svg>"#,
        #"<svg width="10" height="10" onload="alert(1)"/>"#,
        #"<svg width="10" height="10"><image href="https://example.com/a.png"/></svg>"#,
        #"<svg width="10" height="10"><image href="data:image/svg+xml;base64,AAAA"/></svg>"#,
        #"<svg width="10" height="10"><rect fill="url(https://example.com/#a)"/></svg>"#,
        #"<svg width="10" height="10"><rect style="background:url( 'x.png')"/></svg>"#,
        #"<svg width="10" height="10"><foreignObject/></svg>"#,
        #"<svg width="10" height="10"><a href="https://example.com"><rect/></a></svg>"#,
        #"<?xml-stylesheet href="x.css"?><svg width="10" height="10"/>"#,
    ])
    func refused(svg: String) {
        guard case .failure = SVGInspection.inspect(svg) else { Issue.record("accepted: \(svg)"); return }
    }

    @Test("Drawings and embedded PNG are accepted")
    func accepted() throws {
        let svg = ##"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><g><rect fill="url(#g)"/><image href="data:image/png;base64,iVBORw0KGgo="/><text fill="#000000">Hi</text></g></svg>"##
        #expect(try SVGInspection.inspect(svg).get() == .drawing(width: 20, height: 10))
    }

    @Test("PlantUML's crash image is recognized, with its root cause")
    func crashImage() throws {
        let svg = ##"<svg width="300" height="80"><g><text fill="#000000">An error has occurred!</text><text fill="#000000">PlantUML ($version$) has crashed.</text><text fill="#000000">RootCause java.io.IOException: Error: Graphviz: Rejected graph: The drawing is larger than 16384 points</text></g></svg>"##
        #expect(try SVGInspection.inspect(svg).get() ==
            .crash(cause: "java.io.IOException: Error: Graphviz: Rejected graph: The drawing is larger than 16384 points"))
    }

    @Test("Font families are rewritten to the bundled ones")
    func normalized() {
        let svg = #"<svg><text font-family="sans-serif">a</text><text font-family="monospace">b</text></svg>"#
        #expect(SVGInspection.normalizeFonts(svg) ==
            #"<svg><text font-family="Liberation Sans">a</text><text font-family="Liberation Mono">b</text></svg>"#)
    }
}
