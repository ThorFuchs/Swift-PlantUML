// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Reads the engine's SVG: recognizes PlantUML's error image, checks that the
/// drawing contains only drawing elements that refer to nothing outside
/// themselves, and finds its size.
enum SVGInspection {
    enum Outcome: Equatable {
        /// A drawing and its size in points.
        case drawing(width: Double, height: Double)
        /// PlantUML's error image: the 1-based line in the engine's source, and the message.
        case syntaxError(line: Int?, message: String)
        /// PlantUML's crash image, with the root cause it names.
        case crash(cause: String)
        /// PlantUML's "Diagram not supported by this release" image, with the
        /// `@start…` directive it names.
        case unsupported(directive: String?)
    }

    /// The elements PlantUML writes. Links are removed by `host.js` before this check.
    static let elements: Set<String> = [
        "svg", "g", "defs", "title", "desc", "text", "tspan", "rect", "line", "path", "polygon", "polyline",
        "circle", "ellipse", "image", "linearGradient", "radialGradient", "stop", "filter", "feGaussianBlur",
        "feColorMatrix", "feOffset", "feBlend", "feFlood", "feComposite", "feMerge", "feMergeNode", "clipPath",
    ]

    /// Checks `svg` and returns what it shows, or a reason it can't be returned.
    static func inspect(_ svg: String) -> Result<Outcome, PlantUMLError> {
        let reader = Reader()
        let parser = XMLParser(data: Data(svg.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = reader
        guard parser.parse(), reader.failure == nil else {
            return .failure(.engine(reader.failure ?? "The SVG isn't well-formed: \(parser.parserError.map { String(describing: $0) } ?? "unknown error")"))
        }
        if let error = reader.errorImage() { return .success(error) }
        guard let width = reader.width, let height = reader.height, width.isFinite, height.isFinite, width > 0, height > 0 else {
            return .failure(.engine("The SVG has no size"))
        }
        return .success(.drawing(width: width, height: height))
    }

    /// Rewrites every `font-family` to the family it resolves to, so
    /// measurement and drawing use the same font.
    static func normalizeFonts(_ svg: String, handwriting: Bool = false) -> String {
        let pattern = try! NSRegularExpression(pattern: #"font-family="([^"]*)""#)
        var result = ""
        var last = svg.startIndex
        for match in pattern.matches(in: svg, range: NSRange(svg.startIndex..., in: svg)) {
            guard let whole = Range(match.range, in: svg), let value = Range(match.range(at: 1), in: svg) else { continue }
            result += svg[last..<whole.lowerBound]
            let family = String(svg[value]).replacingOccurrences(of: "&quot;", with: "")
            result += #"font-family="\#(PlantUMLFonts.resolvedFamily(family, handwriting: handwriting))""#
            last = whole.upperBound
        }
        result += svg[last...]
        return result
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var failure: String?
        var width: Double?
        var height: Double?
        private var depth = 0
        /// Text elements in document order: their text and fill.
        private var texts: [(text: String, fill: String?)] = []
        private var textDepth: Int?

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            depth += 1
            guard failure == nil else { return }
            guard SVGInspection.elements.contains(name) else { return fail("The SVG contains a <\(name)> element") }
            if depth == 1 {
                guard name == "svg" else { return fail("The root element isn't <svg>") }
                width = Self.number(attributes["width"])
                height = Self.number(attributes["height"])
                if width == nil || height == nil, let box = attributes["viewBox"] {
                    let values = box.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
                    if values.count == 4 { width = values[2]; height = values[3] }
                }
            }
            for (key, value) in attributes {
                let lower = key.lowercased()
                if lower.hasPrefix("on") { return fail("The SVG contains an event handler") }
                let compact = value.lowercased().filter { !$0.isWhitespace }
                if compact.contains("javascript:") || compact.contains("@import") || compact.contains("expression(") {
                    return fail("The SVG contains a script reference")
                }
                if lower == "href" || lower == "xlink:href" {
                    let allowed = compact.hasPrefix("#") || (name == "image" && compact.hasPrefix("data:image/png;base64,"))
                    if !allowed { return fail("The SVG refers to an external resource") }
                }
                var rest = compact[...]
                while let range = rest.range(of: "url(") {
                    let after = rest[range.upperBound...].drop { $0 == "'" || $0 == "\"" }
                    if !after.hasPrefix("#") { return fail("The SVG refers to an external resource") }
                    rest = rest[range.upperBound...]
                }
            }
            if name == "text" {
                textDepth = depth
                texts.append(("", attributes["fill"]))
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if textDepth == depth { textDepth = nil }
            depth -= 1
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if textDepth != nil, !texts.isEmpty { texts[texts.count - 1].text += string }
        }

        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
            fail("The SVG contains a processing instruction")
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if textDepth != nil, !texts.isEmpty { texts[texts.count - 1].text += String(decoding: CDATABlock, as: UTF8.self) }
        }

        private func fail(_ message: String) {
            if failure == nil { failure = message }
        }

        /// PlantUML's error image starts with its version line, names the source
        /// line as `[From … (line N) ]`, and writes the message in red.
        func errorImage() -> Outcome? {
            // Directives the release doesn't know draw a page that names the directive.
            if texts.first?.text.trimmingCharacters(in: .whitespaces) == "Diagram not supported by this release of PlantUML" {
                let directive = texts.first(where: { $0.text.trimmingCharacters(in: .whitespaces).hasPrefix("@start") })
                return .unsupported(directive: directive.map { $0.text.trimmingCharacters(in: .whitespaces) })
            }
            // The crash image starts "An error has occurred!" and names a root cause.
            if texts.first?.text.trimmingCharacters(in: .whitespaces) == "An error has occurred!",
               texts.contains(where: { $0.text.contains("has crashed") }) {
                let cause = texts.first(where: { $0.text.hasPrefix("RootCause ") }).map { String($0.text.dropFirst(10)) }
                return .crash(cause: cause ?? "PlantUML crashed")
            }
            guard texts.first?.text.hasPrefix("PlantUML version") == true,
                  let marker = texts.first(where: { $0.text.hasPrefix("[From ") && $0.text.contains("(line ") }) else { return nil }
            var line: Int?
            if let range = marker.text.range(of: "(line ") {
                line = Int(marker.text[range.upperBound...].prefix { $0.isNumber })
            }
            let red = texts.filter { ($0.fill ?? "").uppercased() == "#FF0000" }
                .map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let message = red.isEmpty ? "PlantUML couldn't read the diagram" : red.joined(separator: " ")
            return .syntaxError(line: line, message: message)
        }

        private static func number(_ value: String?) -> Double? {
            guard var value else { return nil }
            if value.hasSuffix("px") { value.removeLast(2) }
            return Double(value)
        }
    }
}
