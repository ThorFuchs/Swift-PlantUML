// SPDX-License-Identifier: Apache-2.0
import Foundation
import VectorKit

extension PlantUMLSVG {
    /// The VectorKit renderer with the bundled fonts, which measured the text.
    ///
    /// - Throws: ``PlantUMLError/engine(_:)`` if the bundled fonts can't be loaded.
    public static func vectorRenderer() throws -> VectorRenderer {
        VectorRenderer(fonts: try PlantUMLFonts.vectorFonts.get())
    }

    /// Draws the diagram as a one-page vector PDF of ``size``, with searchable text.
    ///
    /// The PDF comes from Swift-VectorKit, without WebKit, on the calling
    /// thread. Use the default renderer: its bundled fonts are the ones that
    /// measured the text.
    /// - Parameter renderer: The VectorKit renderer, or `nil` for one with the fonts that
    ///   measured the text: those of ``vectorRenderer()``, and the handwriting font for the notebook look.
    /// - Returns: The PDF data and its size in points.
    /// - Throws: ``PlantUMLError/engine(_:)`` if the fonts can't be loaded, or `VectorKitError`.
    public func pdf(renderer: VectorRenderer? = nil) throws -> VectorPDF {
        try (renderer ?? defaultRenderer()).pdf(from: svg)
    }

    /// Draws the diagram as a PNG with a transparent background.
    ///
    /// - Parameters:
    ///   - scale: Pixels per point; 2 gives a Retina-resolution image.
    ///   - renderer: The VectorKit renderer, or `nil` for one with the fonts that
    ///   measured the text: those of ``vectorRenderer()``, and the handwriting font for the notebook look.
    /// - Returns: The PNG data, its pixel size, and its size in points.
    /// - Throws: ``PlantUMLError/engine(_:)`` if the fonts can't be loaded, or
    ///   `VectorKitError` for an invalid scale, an image over
    ///   `VectorRenderer.maximumPixelCount`, or an SVG that can't be drawn.
    public func png(scale: Double = 2, renderer: VectorRenderer? = nil) throws -> VectorImage {
        try (renderer ?? defaultRenderer()).png(from: svg, scale: scale)
    }

    /// The renderer with the fonts that measured this drawing's text.
    private func defaultRenderer() throws -> VectorRenderer {
        VectorRenderer(fonts: try PlantUMLFonts.vectorFonts(for: svg))
    }
}
