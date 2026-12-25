// SPDX-License-Identifier: Apache-2.0
import DiagramKitWeb
import Foundation
@testable import PlantUML
import PDFKit
import Testing
import VectorKit

/// The notebook look: options, keys, fonts, SVG and PDF.
@MainActor @Suite(.serialized) struct Notebook {
    static var options: PlantUMLOptions {
        var options = PlantUMLOptions(idPrefix: "fixed")
        options.look = .notebook
        return options
    }

    @Test func theLookIsPartOfTheKeyAndOptional() throws {
        let plain = PlantUMLOptions(idPrefix: "fixed")
        #expect(Self.options != plain && !plain.digest.contains("look"))
        #expect(try PlantUMLRenderer.artworkKey(Samples.sequence.source, options: Self.options) != PlantUMLRenderer.artworkKey(Samples.sequence.source, options: plain))
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!json.contains("look"), "options of earlier versions and new ones read the same")
        #expect(try JSONDecoder().decode(PlantUMLOptions.self, from: Data(json.utf8)).look == .normal)
        #expect(try JSONDecoder().decode(PlantUMLOptions.self, from: JSONEncoder().encode(Self.options)) == Self.options)
    }

    @Test func drawsByHandWithoutTouchingTheNormalLook() async throws {
        let engine = PlantUMLEngine(timeout: .seconds(120))
        let plain = PlantUMLOptions(idPrefix: "fixed")
        let exact = try engine.svg(Samples.sequence.source, options: plain)
        let drawn = try engine.svg(Samples.sequence.source, options: Self.options)
        #expect(drawn.svg.contains(#"font-family="\#(WebNotebook.fontFamily)""#) && !exact.svg.contains(WebNotebook.fontFamily))
        #expect(try engine.svg(Samples.sequence.source, options: plain) == exact, "the looks don't share measurements")
        #expect(try engine.svg(Samples.sequence.source, options: Self.options) == drawn, "deterministic")
        #expect(XMLParser(data: Data(drawn.svg.utf8)).parse())
        let page = try #require(PDFDocument(data: try drawn.pdf().data)?.page(at: 0))
        #expect(page.string?.contains("Web App") == true, "text stays text")
        let artwork = try await PlantUMLRenderer().render(Samples.sequence.source, options: Self.options)
        #expect(artwork.svg == drawn.svg)
    }

    @Test func theHandwritingFontIsDrawn() throws {
        let text = { (family: String) in
            #"<svg xmlns="http://www.w3.org/2000/svg" width="200" height="40"><text x="5" y="25" font-size="20" font-family="\#(family)">Handwriting</text></svg>"#
        }
        let renderer = VectorRenderer(fonts: try #require(PlantUMLFonts.notebookVectorFonts))
        let handwriting = try renderer.png(from: text(WebNotebook.fontFamily)).data
        #expect(try handwriting != renderer.png(from: text("No Such Font")).data, "VectorKit finds \(WebNotebook.fontFamily)")
    }
}
