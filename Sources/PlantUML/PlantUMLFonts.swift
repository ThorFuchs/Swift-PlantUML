// SPDX-License-Identifier: Apache-2.0
import CoreText
import DiagramKitWeb
import Foundation
import VectorKit

/// The bundled fonts, which both measure text for PlantUML's layout and draw
/// it in PDF and PNG, so text always fits the boxes drawn around it.
///
/// Every family in a diagram resolves to Liberation Sans, except monospaced
/// families, which resolve to Liberation Mono. The SVG names the resolved
/// family, so other renderers draw the same font when it's installed. Symbols
/// that Liberation lacks, such as ☑ and ★, come from DejaVu Sans.
enum PlantUMLFonts {
    enum Face: Int, CaseIterable {
        case sans, sansBold, sansItalic, sansBoldItalic, mono, monoBold, symbols

        var file: String {
            switch self {
            case .sans: "LiberationSans-Regular.ttf"
            case .sansBold: "LiberationSans-Bold.ttf"
            case .sansItalic: "LiberationSans-Italic.ttf"
            case .sansBoldItalic: "LiberationSans-BoldItalic.ttf"
            case .mono: "LiberationMono-Regular.ttf"
            case .monoBold: "LiberationMono-Bold.ttf"
            case .symbols: "DejaVuSans-Symbols.ttf"
            }
        }
    }

    static let sansFamily = "Liberation Sans"
    static let monoFamily = "Liberation Mono"

    /// The font data in `Face` order; empty if the resources are missing.
    static let data: [Data] = Face.allCases.compactMap { face in
        PlantUMLEngine.resource("fonts/" + face.file).flatMap { try? Data(contentsOf: $0) }
    }

    /// CoreText descriptors in `Face` order. Descriptors are immutable and safe to share.
    nonisolated(unsafe) static let descriptors: [CTFontDescriptor] = data.compactMap { CTFontManagerCreateFontDescriptorFromData($0 as CFData) }

    /// The VectorKit font set for PDF and PNG: Liberation Sans for `sans-serif`
    /// and Liberation Mono for `monospace`. VectorKit draws characters missing
    /// there in the font of the set that has them, the symbols of DejaVu Sans.
    static let vectorFonts: Result<VectorFontSet, PlantUMLError> = {
        guard data.count == Face.allCases.count else { return .failure(.engine("The bundled fonts are missing")) }
        do {
            return .success(try VectorFontSet(fonts: data, sansSerif: Face.sans.rawValue, monospace: Face.mono.rawValue))
        } catch {
            return .failure(.engine("The bundled fonts can't be loaded: \(error)"))
        }
    }()

    /// The bundled fonts and the system's handwriting font, for the notebook
    /// look; nil where the system has no such font or doesn't let the app read
    /// it. The look then keeps the bundled fonts, for measuring and drawing.
    static let notebookVectorFonts: VectorFontSet? = WebNotebook.fontData.flatMap { handwriting in
        guard data.count == Face.allCases.count else { return nil }
        return try? VectorFontSet(fonts: data + [handwriting], sansSerif: Face.sans.rawValue, monospace: Face.mono.rawValue)
    }

    /// The font set that measured the text of `svg`.
    static func vectorFonts(for svg: String) throws -> VectorFontSet {
        if svg.contains(#"font-family="\#(WebNotebook.fontFamily)""#), let fonts = notebookVectorFonts { return fonts }
        return try vectorFonts.get()
    }

    /// PlantUML shows a JSON or YAML `null` as ␀, which no bundled font has; ∅ stands in for it.
    static func drawable(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2400}", with: "\u{2205}")
    }

    /// Whether a CSS or Java font family name means a monospaced font.
    static func isMonospaced(_ family: String) -> Bool {
        let lower = family.lowercased()
        return lower.contains("mono") || lower.contains("courier") || lower.contains("consol") || lower == "menlo"
    }

    /// The family a diagram's `font-family` resolves to: a bundled one, or the
    /// system's handwriting font for text that isn't monospaced.
    static func resolvedFamily(_ family: String, handwriting: Bool = false) -> String {
        isMonospaced(family) ? monoFamily : handwriting ? WebNotebook.fontFamily : sansFamily
    }

    /// The face for a family, weight and style.
    static func face(family: String, bold: Bool, italic: Bool) -> Face {
        if isMonospaced(family) { return bold ? .monoBold : .mono }
        switch (bold, italic) {
        case (false, false): return .sans
        case (true, false): return .sansBold
        case (false, true): return .sansItalic
        case (true, true): return .sansBoldItalic
        }
    }
}

/// Measures text with CoreText in the bundled fonts, for the engine's canvas and `getBBox`.
enum TextMeasurer {
    private static let lock = NSLock()
    /// Guarded by `lock`. Fonts by CSS font string.
    nonisolated(unsafe) private static var fonts: [String: CTFont] = [:]

    /// `[width, inkAscent, inkDescent, fontAscent, fontDescent]` of `text` in the CSS `font`, in points.
    static func metrics(of text: String, font css: String) -> [Double] {
        let text = PlantUMLFonts.drawable(text)
        let font = self.font(for: css)
        let fontAscent = Double(CTFontGetAscent(font))
        let fontDescent = Double(CTFontGetDescent(font))
        guard !text.isEmpty else { return [0, 0, 0, fontAscent, fontDescent] }
        let line = CTLineCreateWithAttributedString(attributed(text, font: font))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let values = [width, Double(ink.maxY), Double(-ink.minY), fontAscent, fontDescent]
        return values.map { $0.isFinite ? $0 : 0 }
    }

    /// The same in the system's handwriting font, except for monospaced text.
    static func handwritingMetrics(of text: String, font css: String) -> [Double] {
        guard !PlantUMLFonts.isMonospaced(parse(css).family) else { return metrics(of: text, font: css) }
        return WebNotebook.measurer.metrics(of: PlantUMLFonts.drawable(text), font: css)
    }

    /// `text` in `font`, with the characters it lacks in DejaVu Sans, as VectorKit draws them.
    /// Without this, CoreText would measure them in a font of the system.
    private static func attributed(_ text: String, font: CTFont) -> NSAttributedString {
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        let result = NSMutableAttributedString(string: text, attributes: [key: font])
        guard !has(text, font), PlantUMLFonts.descriptors.indices.contains(PlantUMLFonts.Face.symbols.rawValue) else { return result }
        let symbols = CTFontCreateWithFontDescriptor(PlantUMLFonts.descriptors[PlantUMLFonts.Face.symbols.rawValue], CTFontGetSize(font), nil)
        for index in text.indices {
            let character = String(text[index])
            if !has(character, font), has(character, symbols) {
                result.addAttribute(key, value: symbols, range: NSRange(index...index, in: text))
            }
        }
        return result
    }

    /// Whether `font` has a glyph for every character of `text`.
    private static func has(_ text: String, _ font: CTFont) -> Bool {
        let characters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        return CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
    }

    /// The CoreText font for a CSS font shorthand such as `italic bold 14px sans-serif`, cached.
    static func font(for css: String) -> CTFont {
        lock.lock()
        defer { lock.unlock() }
        if let cached = fonts[css] { return cached }
        let parsed = parse(css)
        let face = PlantUMLFonts.face(family: parsed.family, bold: parsed.bold, italic: parsed.italic)
        let font: CTFont = if PlantUMLFonts.descriptors.indices.contains(face.rawValue) {
            CTFontCreateWithFontDescriptor(PlantUMLFonts.descriptors[face.rawValue], parsed.size, nil)
        } else {
            CTFontCreateWithName("Helvetica" as CFString, parsed.size, nil)
        }
        if fonts.count > 512 { fonts.removeAll() }
        fonts[css] = font
        return font
    }

    /// Parses `[style] [weight] <size>px family[, family…]`.
    static func parse(_ css: String) -> (size: CGFloat, bold: Bool, italic: Bool, family: String) {
        let tokens = css.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var size: CGFloat = 12
        var bold = false
        var italic = false
        var familyStart = tokens.count
        for (index, token) in tokens.enumerated() {
            let lower = token.lowercased()
            if lower.hasSuffix("px"), let value = Double(lower.dropLast(2)), value.isFinite, value > 0 {
                size = CGFloat(min(value, 1_000))
                familyStart = index + 1
                break
            }
            if lower == "bold" || lower == "bolder" || (Int(lower).map { $0 >= 600 } ?? false) { bold = true }
            if lower == "italic" || lower == "oblique" { italic = true }
        }
        let rest = tokens[min(familyStart, tokens.count)...].joined(separator: " ")
        let first = rest.split(separator: ",").first.map(String.init) ?? ""
        let family = first.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        return (size, bold, italic, family.isEmpty ? "sans-serif" : family)
    }
}
