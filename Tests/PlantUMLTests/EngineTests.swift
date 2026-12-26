// SPDX-License-Identifier: Apache-2.0
import Foundation
import PDFKit
import Testing
@testable import PlantUML

@Suite("Engine")
struct EngineTests {
    /// One engine for the whole suite, so tests also check that renders don't affect each other. Its
    /// deadline is generous: these tests check output, and on the iOS simulator renders run while the
    /// deadline test's abandoned render still uses a core.
    static let suiteEngine = PlantUMLEngine(timeout: .seconds(60))
    let engine = EngineTests.suiteEngine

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
        let fresh = try PlantUMLEngine(timeout: .seconds(120)).svg(Samples.sequence.source)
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

    @Test("Diagram types the bundled PlantUML can't draw are rejected at their @start line", arguments: [
        "chronology", "files", "board", "git", "hcl", "wire", "flow", "bpm", "def", "explain", "ditaa",
    ])
    func unsupportedType(type: String) throws {
        do {
            _ = try engine.svg("' \(type)\n@start\(type)\nA\n@end\(type)")
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == 2 && diagnostic.column == 1)
            #expect(diagnostic.message.contains("bundled PlantUML"))
        }
    }

    @Test("Network, packet and Ditaa diagrams inside @startuml are rejected with their own markers named", arguments: [
        ("@startuml\nnwdiag {\n  network lan {\n    a;\n  }\n}\n@enduml", 2, "@startnwdiag"),
        ("' a packet\n\n  packetdiag {\n  0-15: Port\n}", 3, "@startpacketdiag"),
        ("@startuml\nditaa\n+--+\n@enduml", 2, "Ditaa"),
    ])
    func ownMarkers(source: String, line: Int, hint: String) throws {
        do {
            _ = try engine.svg(source)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == line)
            #expect(diagnostic.message.contains(hint))
        }
    }

    @Test("Unknown diagram types are named")
    func unknownType() throws {
        do {
            _ = try engine.svg("@startsequence\nA -> B\n@endsequence")
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == 1)
            #expect(diagnostic.message.contains("@startsequence"))
        }
    }

    @Test("Engine crashes on Creole rules and dark-only style colours point at the construct", arguments: [
        ("@startcreole\nThe plan\n----\nThe result\n@endcreole", 3, 1, "Horizontal rules"),
        ("@startcreole\n= Notes\n== Part two ==\ntext\n@endcreole", 3, 1, "Horizontal rules"),
        ("@startuml\n<style>\nroot { FontColor #000000 }\n@media (prefers-color-scheme: dark) {\n  root {\n    FontColor #FFFFFF\n    LineColor #E2E8F0\n  }\n}\n</style>\nAlice -> Bob\n@enduml", 7, 5, "#E2E8F0"),
        ("@startuml\n<style>\n@media dark {\n  class { BackgroundColor #1E1B4B }\n}\n</style>\nclass Foo\n@enduml", 4, 3, "outside the @media block"),
    ])
    func crashes(source: String, line: Int, column: Int, hint: String) throws {
        do {
            _ = try engine.svg(source)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.line == line && diagnostic.column == column)
            #expect(diagnostic.message.contains(hint))
        }
    }

    @Test("A crash doesn't change later renders")
    func freshAfterCrash() throws {
        let engine = PlantUMLEngine(timeout: .seconds(120))
        let sequence = (0..<10).map { "Alice -> Bob : message \($0)" }.joined(separator: "\n")
        let before = try engine.svg(sequence)
        #expect(throws: PlantUMLError.self) {
            try engine.svg("@startuml\n<style>\n@media dark {\n  class { BackgroundColor #1E1B4B }\n}\n</style>\nclass Foo\n@enduml")
        }
        #expect(try engine.svg(sequence) == before)
    }

    @Test("Rules in notes and dark colours with a light value still render")
    func crashNeighbours() throws {
        _ = try engine.svg("@startcreole\ntext\n  ----\ntext\n@endcreole")
        _ = try engine.svg("@startuml\nAlice -> Bob\nnote right\n  above\n  ----\n  below\nend note\n@enduml")
        _ = try engine.svg("@startuml\n<style>\nroot { FontColor #000000 }\n@media (prefers-color-scheme: dark) {\n  root { FontColor #FFFFFF }\n}\n</style>\nAlice -> Bob\n@enduml", options: PlantUMLOptions(dark: true))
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
        let tall = Self.messages(1_000)
        do {
            _ = try engine.svg(tall)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.message == PlantUMLEngine.tooLargeMessage, "\(diagnostic)")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test("Graphviz's size limit gives the same message")
    func tooLargeForGraphviz() {
        // A chain of classes, taller than the limit: Graphviz refuses it before PlantUML's own check.
        let chain = (0..<250).map { "class C\($0)\nC\($0) --> C\($0 + 1)" }.joined(separator: "\n")
        do {
            _ = try engine.svg(chain)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.message == PlantUMLEngine.tooLargeMessage, "\(diagnostic)")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test("PlantUML's, Graphviz's and the output check's size limits give one message", arguments: [
        PlantUMLEngine.Output.failure("java.lang.RuntimeException: Diagram too large for browser rendering: 157x28610 (max 16384; override via the maxSvgSize option, or set it to 0 to disable this check)"),
        .image(svg: "<svg/>", outcome: .success(.crash(cause: "java.io.IOException: Error: Graphviz: Rejected graph: The drawing is larger than 16384 points"))),
        .image(svg: "<svg/>", outcome: .success(.drawing(width: 20_000, height: 10))),
    ])
    func tooLargeMessage(output: PlantUMLEngine.Output) throws {
        let job = try PlantUMLRenderer.Job(PlantUMLRenderer.Request("Alice -> Bob"))
        do {
            _ = try PlantUMLEngine.result(of: output, for: job)
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.message == "The diagram is too large: it is larger than 16384 points")
        }
    }

    @Test("A graph diagram or a crash doesn't change how later diagrams are read")
    func independentOfEarlierRenders() throws {
        // PlantUML tries the factory that read the previous diagram first for sources of ten lines or more,
        // which made these messages a description diagram after a class diagram, laid out by Graphviz.
        let sequence = Self.messages(10)
        // The test checks output, not speed: debug builds under parallel tests take seconds per render.
        let reference = try PlantUMLEngine(timeout: .seconds(120)).svg(sequence)
        #expect(reference.svg.contains("participant-lifeline"))
        let engine = PlantUMLEngine(timeout: .seconds(120))
        _ = try engine.svg(Samples.classDiagram.source)
        #expect(try engine.svg(sequence) == reference)
        #expect(throws: PlantUMLError.self) { try engine.svg(Self.mediaCrash) }
        #expect(try engine.svg(sequence) == reference)
        _ = try engine.svg(Samples.component.source)
        do {
            _ = try engine.svg(Self.messages(1_000))
            Issue.record("expected a parse error")
        } catch PlantUMLError.parse(let diagnostic) {
            #expect(diagnostic.message == PlantUMLEngine.tooLargeMessage, "\(diagnostic)")
        }
        #expect(try engine.svg(sequence) == reference)
    }

    @Test("Concurrent renders on one engine each get their own result")
    func concurrentRenders() throws {
        let sequence = Self.messages(10)
        let expectedSequence = try PlantUMLEngine(timeout: .seconds(120)).svg(sequence)
        let expectedClass = try PlantUMLEngine(timeout: .seconds(120)).svg(Samples.classDiagram.source)
        enum Expected { case drawing(PlantUMLSVG), parse(String) }
        let cases: [(String, Expected)] = [
            (sequence, .drawing(expectedSequence)),
            (Samples.classDiagram.source, .drawing(expectedClass)),
            (Self.mediaCrash, .parse("outside the @media block")),
            ("@startcreole\nThe plan\n----\nThe result\n@endcreole", .parse("Horizontal rules")),
            (Self.messages(1_000), .parse(PlantUMLEngine.tooLargeMessage)),
        ]
        let jobs = cases + cases
        // Long enough for every render to wait for all the others, and for the contexts dropped after crashes.
        let engine = PlantUMLEngine(timeout: .seconds(180))
        let sources = jobs.map(\.0)
        let results = Results(count: sources.count)
        DispatchQueue.concurrentPerform(iterations: sources.count) { index in
            results.set(index, Result { try engine.svg(sources[index]) })
        }
        for (index, (source, expected)) in jobs.enumerated() {
            let name = String(source.prefix(40))
            guard let result = results.get(index) else {
                Issue.record("\(name): no result")
                continue
            }
            switch (expected, result) {
            case (.drawing(let drawing), .success(let actual)):
                #expect(actual == drawing, "\(name)")
            case (.parse(let message), .failure(let error)):
                guard case .parse(let diagnostic)? = error as? PlantUMLError else {
                    Issue.record("\(name): unexpected \(error)")
                    continue
                }
                #expect(diagnostic.message.contains(message), "\(name): \(diagnostic)")
            default:
                Issue.record("\(name): unexpected \(result)")
            }
        }
    }

    /// `count` messages from Alice to Bob, without `@startuml`.
    static func messages(_ count: Int) -> String {
        (0..<count).map { "Alice -> Bob : message \($0)" }.joined(separator: "\n")
    }

    /// A dark-only style colour: crashes the bundled PlantUML after it read the class diagram.
    static let mediaCrash = "@startuml\n<style>\n@media dark {\n  class { BackgroundColor #1E1B4B }\n}\n</style>\nclass Foo\n@enduml"

    /// Results collected from several threads.
    final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Result<PlantUMLSVG, any Error>?]

        init(count: Int) { values = Array(repeating: nil, count: count) }

        func set(_ index: Int, _ value: Result<PlantUMLSVG, any Error>) {
            lock.lock()
            values[index] = value
            lock.unlock()
        }

        func get(_ index: Int) -> Result<PlantUMLSVG, any Error>? {
            lock.lock()
            defer { lock.unlock() }
            return values[index]
        }
    }

    @Test("A render that misses its deadline fails at once, and the engine keeps working")
    func deadline() throws {
        // Hundreds of sequence participants take PlantUML minutes to lay out, in one script call:
        // 300 take several seconds even in release builds, and twice as long as 250, which was
        // enough in every build. The abandoned render keeps a core busy until it finishes, so not more.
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
        // The engine continues with a fresh context. On a loaded simulator even a small render can miss
        // five seconds, and the engine must recover from that as well, so it gets a few attempts.
        let attempts = 4
        for attempt in 1...attempts {
            // Let the abandoned render finish, so it takes no core from this test's next render or
            // from the tests that run after this one, and load the context outside the deadline.
            engine.waitForAbandonedRenders()
            engine.prewarm()
            do {
                let drawing = try engine.svg("Alice -> Bob : after the timeout")
                #expect(drawing.svg.contains("after the timeout"))
                break
            } catch PlantUMLError.engine(let message) where message.contains("longer than") && attempt < attempts {
                continue
            }
        }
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

    @Test("Symbols missing from Liberation are measured in DejaVu Sans, as they are drawn")
    func symbolMeasurement() {
        // DejaVu Sans's advance widths of ★ and ☑, in 1/2048 em.
        #expect(abs(TextMeasurer.metrics(of: "★", font: "normal 1000px sans-serif")[0] * 2.048 - 1836) < 1)
        #expect(abs(TextMeasurer.metrics(of: "☑", font: "bold 1000px monospace")[0] * 2.048 - 1836) < 1)
        let sum = TextMeasurer.metrics(of: "a", font: "normal 100px sans-serif")[0] + TextMeasurer.metrics(of: "★", font: "normal 100px sans-serif")[0]
        #expect(abs(TextMeasurer.metrics(of: "a★", font: "normal 100px sans-serif")[0] - sum) < 0.5)
        #expect(TextMeasurer.metrics(of: "␀", font: "normal 14px sans-serif") == TextMeasurer.metrics(of: "∅", font: "normal 14px sans-serif"))
    }

    @Test("Symbols are drawn, not shown as empty boxes")
    func symbolsAreDrawn() throws {
        let drawing = try engine.svg("@startjson\n{\"done\": true, \"open\": false, \"none\": null, \"stars\": \"★☆\"}\n@endjson")
        #expect(!drawing.svg.contains("␀"))
        let text = try #require(PDFDocument(data: drawing.pdf().data)?.string)
        for symbol in ["☑", "☐", "∅", "★", "☆"] {
            #expect(drawing.svg.contains(symbol) && text.contains(symbol), "\(symbol)")
        }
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

    @Test("PlantUML's not-supported image is recognized, with its directive")
    func unsupportedImage() throws {
        let svg = ##"<svg width="400" height="200"><g><text fill="#000000">Diagram not supported by this release of PlantUML</text><text fill="#000000"> </text><text fill="#000000">Sorry, but the following directive </text><text fill="#000000">@startboard</text><text fill="#000000"> is not recognized.</text></g></svg>"##
        #expect(try SVGInspection.inspect(svg).get() == .unsupported(directive: "@startboard"))
        let prepared = PlantUMLSource.Prepared(text: "", addedLines: 0, source: "\n@startboard\nA\n@endboard")
        let diagnostic = PlantUMLSource.diagnose(unsupportedDirective: "@startboard", in: prepared)
        #expect(diagnostic.line == 2 && diagnostic.message.contains("@startwbs"))
    }

    @Test("Font families are rewritten to the bundled ones")
    func normalized() {
        let svg = #"<svg><text font-family="sans-serif">a</text><text font-family="monospace">b</text></svg>"#
        #expect(SVGInspection.normalizeFonts(svg) ==
            #"<svg><text font-family="Liberation Sans">a</text><text font-family="Liberation Mono">b</text></svg>"#)
    }
}
