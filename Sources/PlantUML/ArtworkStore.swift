// SPDX-License-Identifier: Apache-2.0
import CryptoKit
import Foundation

/// The persistent identity of rendered artwork.
///
/// Equal keys mean byte-identical SVG on the same operating system. A key
/// covers the exact UTF-8 bytes of the source, every render option, the
/// resolved SVG ID prefix, the bundled PlantUML and Graphviz versions and the
/// renderer's output revision, so artwork from an older engine never matches.
/// Use ``digest`` as a file name or database key in a persistent ``ArtworkStore``.
public struct ArtworkKey: Hashable, Codable, Sendable {
    /// The renderer's output revision. It changes when artwork for the same
    /// inputs changes, so entries from an older version of the package miss.
    public static let currentRevision = 1

    /// The SHA-256 of the source's UTF-8 bytes, as lowercase hexadecimal.
    public let sourceSHA256: String
    /// A stable description of the render options without the ID prefix.
    public let optionsDigest: String
    /// The SVG ID prefix used for the render.
    public let idPrefix: String
    /// The bundled PlantUML version, ``PlantUMLRenderer/plantUMLVersion``.
    public let plantUMLVersion: String
    /// The Graphviz version that lays out graph diagrams, ``PlantUMLRenderer/graphvizVersion``.
    public let graphvizVersion: String
    /// The renderer's output revision, ``currentRevision``.
    public let revision: Int

    /// Creates the key for a source rendered by this version of the package.
    ///
    /// - Parameters:
    ///   - source: The diagram in PlantUML's language.
    ///   - options: The render options.
    /// - Throws: ``PlantUMLError/invalidOptions(_:)`` if the ID prefix is invalid.
    public init(source: String, options: PlantUMLOptions = PlantUMLOptions()) throws {
        let bytes = Data(source.utf8)
        sourceSHA256 = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        optionsDigest = options.digest
        idPrefix = try options.resolvedIDPrefix(for: bytes)
        plantUMLVersion = PlantUMLRenderer.plantUMLVersion
        graphvizVersion = PlantUMLRenderer.graphvizVersion
        revision = Self.currentRevision
    }

    /// The engine version that produced the artwork, as in ``Artwork/engineVersion``.
    public var engineVersion: String { PlantUMLRenderer.engineVersion(plantUML: plantUMLVersion, graphviz: graphvizVersion, revision: revision) }

    /// A SHA-256 of every field, as 64 lowercase hexadecimal digits: a file name for a disk store.
    public var digest: String {
        let canonical = [sourceSHA256, optionsDigest, idPrefix, plantUMLVersion, graphvizVersion, "\(revision)"].joined(separator: "\n")
        return SHA256.hash(data: Data(canonical.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Storage for rendered artwork, shared by renderers and by the app.
///
/// A renderer asks its store before it draws a diagram and saves each new
/// artwork it draws. Parse errors aren't stored. Implementations may evict
/// entries at any time and must be safe to call from any task. A disk store
/// can encode ``Artwork`` with `Codable` and use ``ArtworkKey/digest`` as a file name.
public protocol ArtworkStore: Sendable {
    /// Returns stored artwork, or `nil` if there is none.
    ///
    /// - Parameter key: The artwork's key.
    func artwork(for key: ArtworkKey) async -> Artwork?

    /// Saves artwork, replacing any entry for the key.
    ///
    /// - Parameters:
    ///   - artwork: Artwork from the renderer.
    ///   - key: The artwork's key.
    func store(_ artwork: Artwork, for key: ArtworkKey) async
}

/// A bounded in-memory ``ArtworkStore``, the default for new renderers.
public final class MemoryArtworkStore: ArtworkStore, @unchecked Sendable {
    /// Wraps a key for `NSCache`.
    private final class CacheKey: NSObject {
        let value: ArtworkKey
        init(_ value: ArtworkKey) { self.value = value }
        override var hash: Int { value.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? CacheKey)?.value == value }
    }
    /// NSCache is thread-safe.
    private let cache = NSCache<CacheKey, Artwork>()

    /// Creates an empty store.
    ///
    /// - Parameter countLimit: The number of entries kept before eviction starts.
    public init(countLimit: Int = 4_000) {
        cache.countLimit = countLimit
    }

    /// Returns stored artwork, or `nil` if there is none.
    ///
    /// - Parameter key: The artwork's key.
    public func artwork(for key: ArtworkKey) async -> Artwork? {
        cache.object(forKey: CacheKey(key))
    }

    /// Saves artwork, replacing any entry for the key.
    ///
    /// - Parameters:
    ///   - artwork: Artwork from the renderer.
    ///   - key: The artwork's key.
    public func store(_ artwork: Artwork, for key: ArtworkKey) async {
        cache.setObject(artwork, forKey: CacheKey(key))
    }
}
