// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Checks diagram source before the engine sees it, and prepares it.
///
/// PlantUML's preprocessor can include files and URLs, load JSON and embed
/// images. The engine's loaders refuse all of them, but the source is checked
/// first so a rejection names the line and column.
enum PlantUMLSource {
    /// Diagram types the bundled engine can't draw: Ditaa and the LaTeX-based
    /// types aren't in PlantUML's MIT build, and DOT belongs to Swift-GraphViz.
    static let unsupportedTypes: [String: String] = [
        "ditaa": "Ditaa diagrams aren't supported",
        "latex": "LaTeX diagrams aren't supported",
        "math": "Math diagrams aren't supported; use Swift-KaTeX or Swift-Typst",
        "dot": "DOT diagrams aren't supported here; use Swift-GraphViz",
        "jcckit": "JCCKit charts aren't supported",
    ]

    /// The source as the engine gets it, and how many lines were added before it.
    struct Prepared: Equatable {
        let text: String
        let addedLines: Int
    }

    /// Validates `source` and wraps it in `@startuml` … `@enduml` if it has no `@start` line.
    static func prepare(_ source: String) throws -> Prepared {
        var starts: [(type: String, offset: Int)] = []
        var offset = 0
        for line in lines(of: source) {
            let trimmed = line.text.drop { $0 == " " || $0 == "\t" }
            let leading = line.text.utf16.count - trimmed.utf16.count
            let lower = trimmed.lowercased()
            let lineStart = offset + leading
            if lower.hasPrefix("@start") {
                let type = String(lower.dropFirst(6).prefix { $0.isLetter })
                starts.append((type, lineStart))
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
        if let start = starts.first {
            if let message = unsupportedTypes[start.type] { throw reject(message, at: start.offset, in: source) }
            return Prepared(text: source, addedLines: 0)
        }
        return Prepared(text: "@startuml\n" + source + "\n@enduml", addedLines: 1)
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
