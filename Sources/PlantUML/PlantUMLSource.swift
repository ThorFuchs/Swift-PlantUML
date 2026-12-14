// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Checks diagram source before the engine sees it, and prepares it.
///
/// PlantUML's preprocessor can include files and URLs, load JSON and embed
/// images. The engine's loaders refuse all of them, but the source is checked
/// first so a rejection names the line and column.
enum PlantUMLSource {
    /// Diagram types the bundled engine can't draw, with what to use instead.
    ///
    /// Ditaa and the LaTeX-based types aren't in PlantUML's MIT build, DOT
    /// belongs to Swift-GraphViz, and the other types are newer than the
    /// bundled PlantUML release, which draws "Diagram not supported by this
    /// release" for them.
    static let unsupportedTypes: [String: String] = [
        "ditaa": "Ditaa diagrams aren't in the bundled PlantUML; draw boxes and arrows with a component diagram (@startuml) instead",
        "latex": "LaTeX diagrams aren't supported",
        "math": "Math diagrams aren't supported; use Swift-KaTeX or Swift-Typst",
        "dot": "DOT diagrams aren't supported here; use Swift-GraphViz",
        "jcckit": "JCCKit charts aren't supported",
        "chronology": "Chronology diagrams (@startchronology) aren't in the bundled PlantUML; use a Gantt diagram (@startgantt) instead",
        "files": "File diagrams (@startfiles) aren't in the bundled PlantUML; use a work breakdown structure (@startwbs) or a mind map (@startmindmap) instead",
        "board": "Board diagrams (@startboard) aren't in the bundled PlantUML; use a work breakdown structure (@startwbs) or a mind map (@startmindmap) instead",
        "git": "Git diagrams (@startgit) aren't in the bundled PlantUML; use a Mermaid gitGraph with Swift-Mermaid instead",
        "hcl": "HCL diagrams (@starthcl) aren't in the bundled PlantUML; use a JSON (@startjson) or YAML (@startyaml) diagram instead",
        "wire": "Wire diagrams (@startwire) aren't in the bundled PlantUML; use a Salt wireframe (@startsalt) instead",
        "flow": "Flow diagrams (@startflow) aren't in the bundled PlantUML; use an activity diagram (@startuml with start and stop) instead",
        "bpm": "BPM diagrams (@startbpm) aren't in the bundled PlantUML; use an activity diagram with swimlanes (@startuml) instead",
        "def": "Definition diagrams (@startdef) aren't in the bundled PlantUML",
        "explain": "Explain diagrams (@startexplain) aren't in the bundled PlantUML",
    ]

    /// Diagram types that the bundled engine draws only with their own
    /// `@start…` marker, keyed by the keyword that opens them.
    static let ownMarkerTypes: [String: String] = [
        "nwdiag": "Network diagrams need their own markers: write @startnwdiag … @endnwdiag instead of @startuml",
        "packetdiag": "Packet diagrams need their own markers: write @startpacketdiag … @endpacketdiag instead of @startuml",
        "ditaa": "Ditaa diagrams aren't in the bundled PlantUML; draw boxes and arrows with a component diagram instead",
    ]

    /// The source as the engine gets it, and how many lines were added before it.
    struct Prepared: Equatable {
        let text: String
        let addedLines: Int
        /// The source as the caller wrote it.
        var source: String = ""
    }

    /// Validates `source` and wraps it in `@startuml` … `@enduml` if it has no `@start` line.
    static func prepare(_ source: String) throws -> Prepared {
        var starts: [(type: String, offset: Int)] = []
        /// The first line that isn't blank or a comment, after the first `@start` line if there is one.
        var firstContent: (text: Substring, offset: Int)?
        var offset = 0
        for line in lines(of: source) {
            let trimmed = line.text.drop { $0 == " " || $0 == "\t" }
            let leading = line.text.utf16.count - trimmed.utf16.count
            let lower = trimmed.lowercased()
            let lineStart = offset + leading
            if lower.hasPrefix("@start") {
                let type = String(lower.dropFirst(6).prefix { $0.isLetter })
                starts.append((type, lineStart))
                if starts.count == 1 { firstContent = nil }
            } else if starts.count <= 1, firstContent == nil, !trimmed.isEmpty, !trimmed.hasPrefix("'") {
                firstContent = (trimmed, lineStart)
            }
            if lower.hasPrefix("!include") || lower.hasPrefix("!import") {
                throw reject("Includes aren't supported: the diagram must be self-contained", at: lineStart, in: source)
            }
            if lower.hasPrefix("!theme"), let from = trimmed.range(of: " from ", options: .caseInsensitive) {
                let column = trimmed.utf16.distance(from: trimmed.startIndex, to: from.lowerBound)
                throw reject("Themes can only come from the bundled set", at: lineStart + column + 1, in: source)
            }
            for (needle, message) in [("%load_json", "Loading JSON isn't supported"), ("<img:", "Images can't be loaded")] {
                if let range = trimmed.range(of: needle, options: .caseInsensitive) {
                    let column = trimmed.utf16.distance(from: trimmed.startIndex, to: range.lowerBound)
                    throw reject(message, at: lineStart + column, in: source)
                }
            }
            offset += line.text.utf16.count + line.terminatorLength
        }
        if starts.count > 1 {
            throw reject("The source contains more than one diagram", at: starts[1].offset, in: source)
        }
        if let start = starts.first, let message = unsupportedTypes[start.type] {
            throw reject(message, at: start.offset, in: source)
        }
        // nwdiag, packetdiag and ditaa inside @startuml: the engine reports an
        // unsupported diagram type or a sequence-diagram syntax error.
        if starts.first.map({ $0.type == "uml" }) ?? true, let content = firstContent {
            let lower = content.text.lowercased()
            let keyword = String(lower.prefix { $0.isLetter })
            let rest = lower.dropFirst(keyword.count).first
            if let message = ownMarkerTypes[keyword], rest == nil || rest == " " || rest == "\t" || rest == "{" || rest == "(" {
                throw reject(message, at: content.offset, in: source)
            }
        }
        if !starts.isEmpty { return Prepared(text: source, addedLines: 0, source: source) }
        return Prepared(text: "@startuml\n" + source + "\n@enduml", addedLines: 1, source: source)
    }

    /// A diagnostic for a failure the engine reports for some constructs it
    /// can't draw, pointing at the construct in the source; `nil` for other failures.
    static func diagnose(engineFailure failure: String, in prepared: Prepared) -> PlantUMLDiagnostic? {
        let source = prepared.source
        if failure.contains("Unsupported diagram type") {
            let offset = firstLine(in: source) { $0.drop { $0 == " " || $0 == "\t" }.lowercased().hasPrefix("@start") }
            let directive = offset.map { start in
                String(String(source.utf16.dropFirst(start))!.prefix { !$0.isWhitespace })
            }
            if let directive, directive.lowercased() != "@startuml" {
                return diagnose(unsupportedDirective: directive, in: prepared)
            }
            return PlantUMLDiagnostic(
                message: "The bundled PlantUML can't draw this diagram type inside @startuml; network and packet diagrams need their own markers (@startnwdiag, @startpacketdiag)",
                utf16Offset: offset, in: source)
        }
        if failure.contains("UHorizontalLine") {
            return PlantUMLDiagnostic(
                message: "Horizontal rules (----, ==== or .... lines, or titled rules such as == Title ==) make the bundled PlantUML crash in Creole diagrams; use a heading (= Title) or a blank line instead",
                utf16Offset: firstLine(in: source, where: isCreoleRule), in: source)
        }
        if let range = failure.range(of: "IllegalArgumentException: null/") {
            let value = String(failure[range.upperBound...].prefix { !$0.isWhitespace })
            let offset = darkOnlyStyleLine(in: source, containing: value.lowercased())
            let message = "The colour \(value) is set inside an @media block without a light value for the same element and property, which makes the bundled PlantUML crash; set that property outside the @media block too"
            return PlantUMLDiagnostic(message: message, utf16Offset: offset, in: source)
        }
        return nil
    }

    /// The diagnostic for PlantUML's "Diagram not supported by this release" image.
    static func diagnose(unsupportedDirective directive: String?, in prepared: Prepared) -> PlantUMLDiagnostic {
        let source = prepared.source
        let offset = firstLine(in: source) { $0.drop { $0 == " " || $0 == "\t" }.lowercased().hasPrefix("@start") }
        let type = directive.map { String($0.lowercased().drop { $0 == "@" }.dropFirst(5).prefix { $0.isLetter }) }
        if let type, let message = unsupportedTypes[type] {
            return PlantUMLDiagnostic(message: message, utf16Offset: offset, in: source)
        }
        let name = directive?.trimmingCharacters(in: .whitespaces) ?? "This diagram type"
        return PlantUMLDiagnostic(message: "\(name) isn't a diagram type the bundled PlantUML knows", utf16Offset: offset, in: source)
    }

    /// A Creole horizontal rule line: `----`, `====`, `....`, or a titled rule
    /// such as `== Title ==`. Rules start in the first column and have no
    /// trailing blanks; PlantUML reads other lines as text.
    static func isCreoleRule(_ line: Substring) -> Bool {
        for mark in ["-", "=", "."] {
            let pair = mark + mark
            if line.count >= 4, line.allSatisfy({ String($0) == mark }) { return true }
            if line.count > 4, line.hasPrefix(pair), line.hasSuffix(pair), line.last != " " {
                let inner = line.dropFirst(2).dropLast(2)
                if !inner.trimmingCharacters(in: .whitespaces).isEmpty, !inner.allSatisfy({ String($0) == mark }) { return true }
            }
        }
        return false
    }

    /// The offset of the first non-blank character of the first line for which
    /// `predicate` is true; the predicate gets the line with its leading blanks.
    private static func firstLine(in source: String, where predicate: (Substring) -> Bool) -> Int? {
        var offset = 0
        for line in lines(of: source) {
            let trimmed = line.text.drop { $0 == " " || $0 == "\t" }
            if predicate(line.text) { return offset + line.text.utf16.count - trimmed.utf16.count }
            offset += line.text.utf16.count + line.terminatorLength
        }
        return nil
    }

    /// The offset of the line inside an `@media` block of a `<style>` block
    /// that sets `value`, or of the first such `@media` line.
    private static func darkOnlyStyleLine(in source: String, containing value: String) -> Int? {
        var offset = 0
        var inStyle = false
        var mediaDepth: Int?
        var depth = 0
        var firstMedia: Int?
        for line in lines(of: source) {
            let trimmed = line.text.drop { $0 == " " || $0 == "\t" }
            let lower = trimmed.lowercased()
            let lineStart = offset + line.text.utf16.count - trimmed.utf16.count
            offset += line.text.utf16.count + line.terminatorLength
            if lower.hasPrefix("<style") { inStyle = true; depth = 0; mediaDepth = nil; continue }
            if lower.hasPrefix("</style") { inStyle = false; continue }
            guard inStyle else { continue }
            if lower.hasPrefix("@media") {
                mediaDepth = depth
                if firstMedia == nil { firstMedia = lineStart }
            } else if mediaDepth != nil, !value.isEmpty {
                let words = lower.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "{" || $0 == "}" || $0 == ";" })
                if words.contains(where: { $0 == value }) { return lineStart }
            }
            depth += lower.filter { $0 == "{" }.count - lower.filter { $0 == "}" }.count
            if let media = mediaDepth, depth <= media { mediaDepth = nil }
        }
        return firstMedia
    }

    private static func reject(_ message: String, at offset: Int, in source: String) -> PlantUMLError {
        .parse(PlantUMLDiagnostic(message: message, utf16Offset: offset, in: source))
    }

    /// The lines of `source` with the UTF-16 length of each line ending (LF, CRLF or CR).
    static func lines(of source: String) -> [(text: Substring, terminatorLength: Int)] {
        var result: [(Substring, Int)] = []
        var start = source.startIndex
        var index = source.startIndex
        while index < source.endIndex {
            let character = source[index]
            if character == "\n" || character == "\r\n" || character == "\r" {
                result.append((source[start..<index], character == "\r\n" ? 2 : 1))
                index = source.index(after: index)
                start = index
            } else {
                index = source.index(after: index)
            }
        }
        result.append((source[start..<source.endIndex], 0))
        return result
    }

    /// The text of the first `title` line, for VoiceOver.
    static func title(of source: String) -> String? {
        for line in lines(of: source) {
            let trimmed = line.text.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("title ") {
                let title = trimmed.dropFirst(6).trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? nil : title
            }
        }
        return nil
    }
}
