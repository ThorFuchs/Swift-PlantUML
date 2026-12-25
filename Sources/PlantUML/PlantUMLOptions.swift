// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import DiagramKitWeb
import Foundation

/// Options that control how a diagram is rendered.
///
/// A diagram's look comes from its source: `skinparam`, `<style>` and the
/// bundled `!theme`s. Rendering is deterministic: the same source, options and
/// ``PlantUMLRenderer/engineVersion`` produce byte-identical SVG. All options
/// are part of the cache key.
///
/// ```swift
/// var options = PlantUMLOptions(dark: true)
/// options.idPrefix = "diagram-2"
/// ```
public struct PlantUMLOptions: Hashable, Sendable, Codable {
    /// Whether PlantUML draws the diagram in its dark mode, with light lines and text on a dark background.
    public var dark: Bool
    /// The prefix for every `id` in the SVG and every reference to one, or
    /// `nil` to derive one from the source and options.
    ///
    /// Give each diagram that is embedded inline in the same HTML page its own
    /// prefix. A prefix has 1 to 64 ASCII letters, digits, `-` or `_`, and
    /// starts with a letter; see ``isValidIDPrefix(_:)``. The derived prefix is
    /// `plantuml-` followed by 16 hexadecimal digits and `-`.
    public var idPrefix: String?
    /// Whether lines and areas are exact or drawn as in a notebook. Defaults to `.normal`.
    ///
    /// The notebook look draws wavering lines and hatched areas on the same
    /// layout, in the system's handwriting font, Noteworthy, instead of the
    /// bundled one; monospaced text
    /// stays monospaced. Areas stay plain where hatching would harm reading, such as
    /// under light text.
    public var look: DiagramLook {
        get { storedLook ?? .normal }
        set { storedLook = newValue == .normal ? nil : newValue }
    }
    /// Nil for the normal look, so options encoded without a look still decode.
    private var storedLook: DiagramLook?

    private enum CodingKeys: String, CodingKey {
        case dark, idPrefix
        case storedLook = "look"
    }

    /// The largest width or height of a drawing, in points.
    ///
    /// A larger diagram is rejected with ``PlantUMLError/parse(_:)``.
    public static let maximumDimension: Double = 16_384

    /// Creates render options.
    /// - Parameters:
    ///   - dark: Whether to use PlantUML's dark mode.
    ///   - idPrefix: The SVG ID prefix, or `nil` to derive one from the input.
    public init(dark: Bool = false, idPrefix: String? = nil) {
        self.dark = dark
        self.idPrefix = idPrefix
    }

    /// Returns whether a string can be used as ``idPrefix``.
    ///
    /// A valid prefix has 1 to 64 characters from `A`–`Z`, `a`–`z`, `0`–`9`,
    /// `-` and `_`, and starts with a letter.
    /// - Parameter prefix: The candidate prefix.
    /// - Returns: `true` if the renderer accepts the prefix.
    public static func isValidIDPrefix(_ prefix: String) -> Bool {
        let scalars = prefix.unicodeScalars
        guard (1...64).contains(scalars.count), let first = scalars.first, first.isASCII,
              CharacterSet.letters.contains(first) else { return false }
        return scalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }
    }

    /// The options without the ID prefix, in a stable textual form.
    var digest: String {
        "v1|dark=\(dark)" + (look == .notebook ? "|look=notebook.\(WebNotebook.version)" : "")
    }

    /// The ID prefix for a render of `source`: the explicit one, or one derived from the source and options.
    func resolvedIDPrefix(for source: Data) throws -> String {
        if let idPrefix {
            guard Self.isValidIDPrefix(idPrefix) else {
                throw PlantUMLError.invalidOptions("The ID prefix must be 1 to 64 ASCII letters, digits, - or _, starting with a letter")
            }
            return idPrefix
        }
        var hash = SHA256()
        hash.update(data: source)
        hash.update(data: Data(digest.utf8))
        let hex = hash.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
        return "plantuml-\(hex)-"
    }
}
