// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import GraphViz

/// Renders PlantUML diagrams into SVG, vector PDF and PNG artwork.
///
/// The SVG comes from ``engine``, which runs PlantUML in JavaScriptCore with
/// Graphviz from Swift-GraphViz. Swift-VectorKit draws the PDF with the
/// bundled fonts that measured the text. Nothing runs in WebKit and all work
/// happens off the main actor. Use ``shared`` for a renderer shared by
/// ``PlantUMLView`` and other callers, or create an instance for a separate
/// cache. The renderer's APIs are isolated to the main actor, except
/// ``svg(_:options:)``.
///
/// Keep one long-lived renderer for the life of the app: loading PlantUML is
/// much slower than rendering a diagram. Call ``prewarm()`` early and
/// ``reset()`` under memory pressure.
///
/// A diagram can't include files or URLs, load data or images, or run code;
/// see <doc:SecurityAndLimits>. Rendering is deterministic: the same source
/// and ``PlantUMLOptions`` produce byte-identical SVG for a given ``engineVersion``.
///
/// ```swift
/// let artwork = try await PlantUMLRenderer.shared.render("Alice -> Bob : hello")
/// let pdf = artwork.pdf
/// ```
@MainActor public final class PlantUMLRenderer {
    /// The renderer used by ``PlantUMLView``.
    public static let shared = PlantUMLRenderer()
    /// The version of PlantUML bundled in this package (`@plantuml/core`).
    public nonisolated static let plantUMLVersion = "1.2026.10"
    /// The Graphviz version that lays out graph diagrams, from Swift-GraphViz.
    public nonisolated static let graphvizVersion = GraphvizEngine.graphvizVersion
    /// An opaque identifier of the rendering engine, stored in ``Artwork/engineVersion``.
    ///
    /// It changes whenever the bundled PlantUML, Graphviz, fonts or this
    /// package's rendering change in a way that can alter output. Discard
    /// persisted artwork whose engine version differs from this value.
    public nonisolated static let engineVersion =
        engineVersion(plantUML: plantUMLVersion, graphviz: graphvizVersion, revision: ArtworkKey.currentRevision)
    /// The maximum source length, measured in Swift characters.
    public nonisolated static let maximumSourceLength = 200_000

    nonisolated static func engineVersion(plantUML: String, graphviz: String, revision: Int) -> String {
        "plantuml-\(plantUML)+graphviz-\(graphviz)+swift-plantuml.\(revision)"
    }

    /// The JavaScriptCore engine that produces the SVG.
    public nonisolated let engine: PlantUMLEngine
    /// Where artwork is looked up before drawing and saved after.
    ///
    /// Replace it before rendering starts to share one memory or disk store
    /// across renderers and app launches. Requests answered from the renderer's
    /// own in-memory cache don't consult the store, and ``reset()`` doesn't empty it.
    public var store: any ArtworkStore

    /// Successful renders and rejected diagrams, keyed by source bytes and options.
    private let cache = ArtworkCache()

    /// Creates a renderer with its own in-memory cache.
    ///
    /// Prefer ``shared`` or one long-lived instance. Renderers share artwork
    /// only if they share a store.
    /// - Parameters:
    ///   - store: Storage for rendered artwork; a new in-memory store by default.
    ///   - engine: The JavaScriptCore engine for SVG.
    public init(store: any ArtworkStore = MemoryArtworkStore(), engine: PlantUMLEngine = .shared) {
        self.store = store
        self.engine = engine
    }

    // MARK: Cache

    /// Returns a cached result without starting a render.
    ///
    /// Only the renderer's in-memory cache is consulted, not the ``store``. A
    /// cached failure is a rejected diagram; engine failures aren't cached.
    /// - Parameters:
    ///   - source: The exact diagram source to look up.
    ///   - options: The options used for the render.
    /// - Returns: The cached success or failure, or `nil` when no entry exists.
    public func cached(_ source: String, options: PlantUMLOptions = PlantUMLOptions()) -> Result<Artwork, any Error>? {
        guard let job = try? Job(Request(source, options: options)) else { return nil }
        return cache.value(job.key)
    }

    /// Returns the persistent key for the artwork of `source` rendered with `options`.
    ///
    /// The renderer uses this key with its ``store``. Equal keys mean byte-identical SVG.
    /// - Parameters:
    ///   - source: The exact diagram source.
    ///   - options: The render options.
    /// - Returns: The artwork's key; its ``ArtworkKey/digest`` suits a file name.
    /// - Throws: ``PlantUMLError/invalidOptions(_:)`` if the ID prefix is invalid.
    public nonisolated static func artworkKey(_ source: String, options: PlantUMLOptions = PlantUMLOptions()) throws -> ArtworkKey {
        try ArtworkKey(source: source, options: options)
    }

    // MARK: Rendering

    /// Renders a diagram into SVG, vector PDF and PNG-ready artwork.
    ///
    /// Results and rejected diagrams are cached by the exact UTF-8 bytes of the
    /// source and all options.
    /// - Parameters:
    ///   - source: The diagram in PlantUML's language. A source without an
    ///     `@start…` line is treated as a UML diagram.
    ///   - options: The render options.
    /// - Returns: The artwork at the size PlantUML laid out.
    /// - Throws: ``PlantUMLError`` for invalid input, invalid options or
    ///   rendering failures, or `CancellationError` when the task is cancelled.
    public func render(_ source: String, options: PlantUMLOptions = PlantUMLOptions()) async throws -> Artwork {
        try Task.checkCancellation()
        let job = try Job(Request(source, options: options))
        return try await resolve([job])[0].get()
    }

    /// One diagram to render with ``render(batch:)``.
    public struct Request: Hashable, Sendable {
        /// The diagram in PlantUML's language.
        public var source: String
        /// The render options.
        public var options: PlantUMLOptions

        /// Creates a request.
        /// - Parameters:
        ///   - source: The diagram in PlantUML's language.
        ///   - options: The render options.
        public init(_ source: String, options: PlantUMLOptions = PlantUMLOptions()) {
            self.source = source
            self.options = options
        }
    }

    /// Renders several diagrams in one turn of the renderer.
    ///
    /// Cached results and artwork in the ``store`` are returned without
    /// rendering. Results are in request order; one diagram's failure doesn't
    /// affect the others.
    /// - Parameter batch: The diagrams to render.
    /// - Returns: The artwork or error for each request, in order.
    /// - Throws: `CancellationError` only.
    public func render(batch: [Request]) async throws -> [Result<Artwork, PlantUMLError>] {
        try Task.checkCancellation()
        var results = [Result<Artwork, PlantUMLError>?](repeating: nil, count: batch.count)
        var jobs: [(index: Int, job: Job)] = []
        for (index, request) in batch.enumerated() {
            do { jobs.append((index, try Job(request))) } catch let error as PlantUMLError { results[index] = .failure(error) }
        }
        let resolved = try await resolve(jobs.map(\.job))
        for (entry, result) in zip(jobs, resolved) { results[entry.index] = result }
        return results.map { $0 ?? .failure(.engine("not rendered")) }
    }

    /// Renders a diagram as SVG, from any thread.
    ///
    /// The same as ``PlantUMLEngine/svg(_:options:)`` on ``engine``, and the
    /// same SVG as ``Artwork/svg``.
    /// - Parameters:
    ///   - source: The diagram in PlantUML's language.
    ///   - options: The render options.
    /// - Returns: The SVG and its size in points.
    /// - Throws: ``PlantUMLError``.
    public nonisolated func svg(_ source: String, options: PlantUMLOptions = PlantUMLOptions()) throws -> PlantUMLSVG {
        try engine.svg(source, options: options)
    }

    // MARK: Lifecycle

    /// Loads PlantUML in JavaScriptCore and the bundled fonts ahead of the first diagram.
    ///
    /// Call this once, early, on a renderer you keep. Failures are ignored; a
    /// later render reports them.
    public func prewarm() async {
        let engine = engine
        await Task.detached(priority: .utility) {
            engine.prewarm()
            _ = PlantUMLFonts.vectorFonts
        }.value
    }

    /// Empties the in-memory cache to reduce memory use.
    ///
    /// Call it when the system reports memory pressure. The ``store`` and the
    /// JavaScriptCore engine are kept.
    public func reset() {
        cache.removeAll()
    }

    // MARK: Implementation

    /// A validated request: the prepared source, the options, the ID prefix and the keys.
    struct Job: Sendable {
        let prepared: PlantUMLSource.Prepared
        let options: PlantUMLOptions
        let idPrefix: String
        let key: ArtworkCache.Key
        let artworkKey: ArtworkKey

        init(_ request: Request) throws {
            guard request.source.count <= PlantUMLRenderer.maximumSourceLength else { throw PlantUMLError.tooLong }
            let bytes = Data(request.source.utf8)
            idPrefix = try request.options.resolvedIDPrefix(for: bytes)
            prepared = try PlantUMLSource.prepare(request.source)
            options = request.options
            key = ArtworkCache.Key(source: bytes, options: request.options.digest + "|id=" + idPrefix)
            artworkKey = try ArtworkKey(source: request.source, options: request.options)
        }
    }

    /// Answers each job from the in-memory cache, the store, or by drawing.
    private func resolve(_ jobs: [Job]) async throws -> [Result<Artwork, PlantUMLError>] {
        var results = [Result<Artwork, PlantUMLError>?](repeating: nil, count: jobs.count)
        var missing: [Int] = []
        for (index, job) in jobs.enumerated() {
            if let hit = cache.value(job.key) {
                results[index] = Self.typed(hit)
            } else if let stored = await store.artwork(for: job.artworkKey) {
                cache.store(job.key, .success(stored))
                results[index] = .success(stored)
            } else {
                missing.append(index)
            }
            try Task.checkCancellation()
        }
        guard !missing.isEmpty else { return results.map { $0! } }

        // SVG in JavaScriptCore and PDF in VectorKit, off the main actor.
        let engine = engine
        let pending = missing.map { jobs[$0] }
        let drawn: [Result<Artwork, PlantUMLError>] = await Task.detached(priority: Task.currentPriority) {
            pending.map { job in
                Result {
                    let drawing = try engine.render(job)
                    let pdf = try drawing.pdf()
                    return Artwork(pdf: pdf.data, svg: drawing.svg, size: drawing.size, engineVersion: Self.engineVersion)
                }.mapError { $0 as? PlantUMLError ?? .engine(String(describing: $0)) }
            }
        }.value
        try Task.checkCancellation()

        for (index, result) in zip(missing, drawn) {
            let job = jobs[index]
            switch result {
            case .success(let artwork):
                cache.store(job.key, .success(artwork))
                await store.store(artwork, for: job.artworkKey)
            case .failure(.parse):
                cache.store(job.key, result.mapError { $0 as any Error })
            case .failure:
                break
            }
            results[index] = result
        }
        return results.map { $0 ?? .failure(.engine("not rendered")) }
    }

    /// Narrows a result to `PlantUMLError`, wrapping any other error as an engine failure.
    private static func typed(_ result: Result<Artwork, any Error>) -> Result<Artwork, PlantUMLError> {
        result.mapError { $0 as? PlantUMLError ?? .engine(String(describing: $0)) }
    }
}
