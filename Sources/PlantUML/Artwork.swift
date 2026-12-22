// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A rendered diagram as vector PDF and SVG, with its size.
///
/// Obtain artwork from ``PlantUMLRenderer/render(_:options:)``. The PDF comes
/// from Swift-VectorKit. Its background is transparent unless the diagram sets
/// one; choose a background that suits the diagram when displaying, exporting,
/// or printing it. ``PlantUMLView`` draws the same PDF, scaling it down when
/// the available width is smaller.
///
/// Artwork is immutable after creation and can be passed between tasks. It's
/// `Codable`, so an app can persist it, for example keyed by
/// ``ArtworkKey/digest`` in an ``ArtworkStore``. Compare ``engineVersion`` with
/// ``PlantUMLRenderer/engineVersion`` to discard artwork from an older engine.
public final class Artwork: @unchecked Sendable, Codable {
    /// A single-page vector PDF with a transparent background.
    public let pdf: Data
    /// SVG markup produced by PlantUML for the same render as ``pdf``.
    ///
    /// The SVG is checked to contain only drawing elements without links or
    /// external references, but it isn't a general-purpose sanitized HTML
    /// fragment. Apply appropriate policies before embedding it elsewhere. Its
    /// text uses Liberation Sans and Liberation Mono, with DejaVu Sans for
    /// symbols they lack; other renderers need those fonts installed to match
    /// the PDF.
    public let svg: String
    /// The diagram's size in points, as laid out by PlantUML.
    public let size: CGSize
    /// The baseline in points from the top of the artwork.
    ///
    /// For a diagram, the baseline is the bottom of the artwork and equals
    /// ``size``'s height. ``PlantUMLView`` doesn't define custom baseline
    /// alignment with adjacent SwiftUI text.
    public let baseline: CGFloat
    /// The ``PlantUMLRenderer/engineVersion`` that produced this artwork.
    public let engineVersion: String
    /// Immutable after creation; only read for drawing.
    let page: CGPDFPage?

    /// Creates artwork from a PDF, its SVG and its size.
    ///
    /// The renderer creates artwork; this initializer lets a custom
    /// ``ArtworkStore`` rebuild it. The baseline is the bottom edge.
    /// - Parameters:
    ///   - pdf: One-page PDF data, drawn scaled to `size`.
    ///   - svg: The SVG markup of the same render.
    ///   - size: The natural size in points.
    ///   - engineVersion: The ``PlantUMLRenderer/engineVersion`` that produced the artwork.
    public init(pdf: Data, svg: String, size: CGSize, engineVersion: String = PlantUMLRenderer.engineVersion) {
        self.pdf = pdf
        self.svg = svg
        self.size = size
        self.baseline = size.height
        self.engineVersion = engineVersion
        page = Self.firstPage(pdf)
    }

    /// The first page of `pdf`, or `nil` if the data isn't a readable PDF.
    private static func firstPage(_ pdf: Data) -> CGPDFPage? {
        CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init)?.page(at: 1)
    }

    /// The persisted fields; the parsed page is recreated when decoding.
    private enum CodingKeys: String, CodingKey { case pdf, svg, size, engineVersion }

    /// Decodes artwork that was encoded with ``encode(to:)``.
    ///
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: `DecodingError` if a value is missing, the size isn't
    ///   positive and finite, or the PDF has no page.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pdf = try container.decode(Data.self, forKey: .pdf)
        svg = try container.decode(String.self, forKey: .svg)
        size = try container.decode(CGSize.self, forKey: .size)
        engineVersion = try container.decode(String.self, forKey: .engineVersion)
        baseline = size.height
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .size, in: container, debugDescription: "Artwork size must be positive and finite")
        }
        page = Self.firstPage(pdf)
        guard page != nil else {
            throw DecodingError.dataCorruptedError(forKey: .pdf, in: container, debugDescription: "Artwork PDF has no page")
        }
    }

    /// Encodes the PDF, SVG, size and engine version.
    ///
    /// - Parameter encoder: The encoder to write to.
    /// - Throws: An error from the encoder.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pdf, forKey: .pdf)
        try container.encode(svg, forKey: .svg)
        try container.encode(size, forKey: .size)
        try container.encode(engineVersion, forKey: .engineVersion)
    }

    /// The largest bitmap ``png(scale:)`` creates, in pixels.
    public static let maximumPixelCount = 64_000_000

    /// Rasterizes the PDF into a PNG image with a transparent background.
    ///
    /// The image is in the sRGB color space and is ``size`` times `scale`
    /// pixels, rounded up. Its resolution metadata is `72 × scale` pixels per
    /// inch, so apps that honor it (such as Preview, Pages and Word) place the
    /// image at ``size`` in points.
    /// - Parameter scale: Pixels per point, such as 2 or 3 for Retina screens
    ///   and 4 or more for print.
    /// - Returns: PNG data.
    /// - Throws: ``PlantUMLError/invalidOptions(_:)`` if `scale` isn't finite and
    ///   positive or the image would exceed ``maximumPixelCount``, and
    ///   ``PlantUMLError/engine(_:)`` if drawing or encoding fails.
    public func png(scale: CGFloat = 2) throws -> Data {
        guard scale.isFinite, scale > 0 else { throw PlantUMLError.invalidOptions("scale must be finite and positive") }
        let width = (size.width * scale).rounded(.up), height = (size.height * scale).rounded(.up)
        guard width >= 1, height >= 1, width * height <= CGFloat(Self.maximumPixelCount) else {
            throw PlantUMLError.invalidOptions("the image would exceed \(Self.maximumPixelCount) pixels")
        }
        guard let page = Self.firstPage(pdf) else { throw PlantUMLError.engine("the PDF has no page") }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PlantUMLError.engine("unable to create a bitmap") }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        // PDF and bitmap contexts share a bottom-left origin; keep the top edge aligned.
        context.translateBy(x: 0, y: height - size.height * scale)
        context.scaleBy(x: size.width * scale / box.width, y: size.height * scale / box.height)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw PlantUMLError.engine("unable to encode PNG") }
        let dpi = 72 * scale
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PlantUMLError.engine("unable to encode PNG") }
        return data as Data
    }
}

/// Draws an `Artwork` at its natural size, scaled down uniformly when narrower space is offered.
struct ArtworkCanvas: View {
    /// The artwork to draw.
    let artwork: Artwork
    /// Whether the canvas may grow beyond the artwork's natural width.
    var allowsUpscaling = false

    /// Fit the PDF inside the offered canvas, even if a parent forces its size.
    static func drawingRect(page: CGRect, canvas: CGSize) -> CGRect {
        guard page.width > 0, page.height > 0, canvas.width > 0, canvas.height > 0 else { return .zero }
        let scale = min(canvas.width / page.width, canvas.height / page.height)
        let size = CGSize(width: page.width * scale, height: page.height * scale)
        return CGRect(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    var body: some View {
        Canvas { context, size in
            guard let page = artwork.page else { return }
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 0, box.height > 0 else { return }
            let rect = Self.drawingRect(page: box, canvas: size)
            guard !rect.isEmpty else { return }
            context.withCGContext { cg in
                cg.translateBy(x: rect.minX, y: rect.maxY)
                cg.scaleBy(x: rect.width / box.width, y: -rect.height / box.height)
                cg.translateBy(x: -box.minX, y: -box.minY)
                cg.drawPDFPage(page)
            }
        }
        .aspectRatio(artwork.size, contentMode: .fit)
        .frame(maxWidth: allowsUpscaling ? .infinity : artwork.size.width)
    }
}

/// A small bounded cache shared by a renderer's views.
final class ArtworkCache: @unchecked Sendable {
    /// The exact source bytes and a textual form of every render option.
    final class Key: NSObject, @unchecked Sendable {
        let source: Data
        let options: String
        init(source: Data, options: String) {
            self.source = source
            self.options = options
        }
        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(source)
            hasher.combine(options)
            return hasher.finalize()
        }
        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return source == other.source && options == other.options
        }
    }

    private final class Box { let value: Result<Artwork, any Error>; init(_ v: Result<Artwork, any Error>) { value = v } }
    private let cache: NSCache<Key, Box> = { let c = NSCache<Key, Box>(); c.countLimit = 4_000; return c }()

    /// Returns the cached result for `key`, if it hasn't been evicted.
    func value(_ key: Key) -> Result<Artwork, any Error>? { cache.object(forKey: key)?.value }
    /// Caches a successful render or a parse error.
    func store(_ key: Key, _ value: Result<Artwork, any Error>) { cache.setObject(Box(value), forKey: key) }
    /// Drops every entry, for example under memory pressure.
    func removeAll() { cache.removeAllObjects() }
}
