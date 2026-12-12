// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An input, argument or rendering failure reported by Swift-PlantUML.
///
/// ``PlantUMLView`` displays the source when rendering fails. Cancellation is
/// reported separately as `CancellationError`.
public enum PlantUMLError: Error, Sendable, Equatable {
    /// The diagram was rejected: PlantUML reported a syntax error, the source
    /// includes a file, a URL or an image, names an unsupported diagram type,
    /// contains more than one diagram, or the drawing is too large.
    ///
    /// The diagnostic contains the reason and, where known, the line.
    case parse(PlantUMLDiagnostic)
    /// The source exceeds ``PlantUMLRenderer/maximumSourceLength``.
    case tooLong
    /// An argument is invalid: an ID prefix, or a PNG scale that isn't finite and positive.
    ///
    /// The associated string describes the problem. Invalid arguments aren't cached.
    case invalidOptions(String)
    /// JavaScriptCore, Graphviz or VectorKit failed or returned no result.
    ///
    /// Engine failures aren't cached. The associated string is diagnostic text
    /// rather than a stable error code.
    case engine(String)
}

/// The reason a diagram was rejected, with its position when known.
///
/// ``line`` and ``column`` are 1-based; ``column`` and ``utf16Offset`` count
/// UTF-16 code units, like `NSRange` and text views.
/// `String.Index(utf16Offset:in:)` converts the offset. Rejected includes,
/// URLs and images have a full position; PlantUML's own syntax errors have a line.
///
/// A diagnostic can be written as a string literal, which sets only its message.
public struct PlantUMLDiagnostic: Hashable, Sendable, Codable, CustomStringConvertible, ExpressibleByStringLiteral {
    /// The reason the diagram was rejected.
    public var message: String
    /// The 1-based line of the problem in the source, if known.
    public var line: Int?
    /// The 1-based column of the problem in its line, in UTF-16 code units, if known.
    public var column: Int?
    /// The zero-based offset of the problem in the source, in UTF-16 code units, if known.
    public var utf16Offset: Int?

    /// Creates a diagnostic.
    /// - Parameters:
    ///   - message: The reason the diagram was rejected.
    ///   - line: The 1-based line, if known.
    ///   - column: The 1-based column in UTF-16 code units, if known.
    ///   - utf16Offset: The zero-based offset in UTF-16 code units, if known.
    public init(message: String, line: Int? = nil, column: Int? = nil, utf16Offset: Int? = nil) {
        self.message = message
        self.line = line
        self.column = column
        self.utf16Offset = utf16Offset
    }

    /// Creates a diagnostic for a problem at a UTF-16 offset in `source`.
    ///
    /// The line and column are derived from the offset; CRLF and CR count as one line end.
    /// - Parameters:
    ///   - message: The reason the diagram was rejected.
    ///   - utf16Offset: The offset of the problem, or `nil` if unknown.
    ///   - source: The source the offset refers to.
    public init(message: String, utf16Offset: Int?, in source: String) {
        self.init(message: message)
        let units = Array(source.utf16)
        guard let offset = utf16Offset, offset >= 0, offset <= units.count else { return }
        var line = 1
        var lineStart = 0
        var index = 0
        while index < offset {
            let unit = units[index]
            if unit == 0x0A || (unit == 0x0D && (index + 1 >= units.count || units[index + 1] != 0x0A)) {
                line += 1
                lineStart = index + 1
            }
            index += 1
        }
        self.line = line
        self.column = offset - lineStart + 1
        self.utf16Offset = offset
    }

    /// Creates a diagnostic that has only a message.
    /// - Parameter value: The reason the diagram was rejected.
    public init(stringLiteral value: String) {
        self.init(message: value)
    }

    /// The message, preceded by the position when it's known.
    public var description: String {
        switch (line, column) {
        case let (line?, column?): "Line \(line), column \(column): \(message)"
        case let (line?, nil): "Line \(line): \(message)"
        default: message
        }
    }
}
