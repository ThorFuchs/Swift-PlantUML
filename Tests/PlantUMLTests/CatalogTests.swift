// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import Foundation
import PlantUML
import Testing

/// The example catalogue in `Examples/Catalog`: the manifest is well formed and every example renders.
@MainActor @Suite(.serialized) struct Catalog {
    struct Manifest: Decodable {
        struct DiagramType: Decodable {
            let id: String
            let title: String
            let symbol: String
            let summary: String
            let examples: [Example]
        }
        struct Example: Decodable {
            let file: String
            let tier: String?
            let title: String
            let summary: String
            let features: [String]
            let darkSafe: Bool
        }
        let schemaVersion: Int
        let engine: String
        let tiers: [String]
        let types: [DiagramType]
    }

    static let directory = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Examples/Catalog")

    static func manifest() throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appending(path: "catalog.json")))
    }

    static func source(_ example: Manifest.Example) throws -> String {
        try String(contentsOf: directory.appending(path: example.file), encoding: .utf8)
    }

    @Test func manifestIsComplete() throws {
        let manifest = try Self.manifest()
        #expect(manifest.schemaVersion == 1 && manifest.engine == "plantuml")
        #expect(manifest.tiers == ["simple", "advanced", "showcase"])
        #expect(Set(manifest.types.map(\.id)).count == manifest.types.count, "type ids are unique")
        var listed: Set<String> = []
        for type in manifest.types {
            #expect(!type.title.isEmpty && !type.symbol.isEmpty && !type.summary.isEmpty, "\(type.id)")
            #expect(type.examples.prefix(manifest.tiers.count).map(\.tier) == manifest.tiers.map(Optional.some), "\(type.id) has one example per tier, in order")
            #expect(type.examples.dropFirst(manifest.tiers.count).allSatisfy { $0.tier == nil }, "\(type.id) lists its variations after the tiers")
            for example in type.examples {
                let name = "\(example.tier ?? "variation")-"
                #expect(example.file.hasPrefix("\(type.id)/\(name)") && example.file.hasSuffix(".puml"), "\(example.file)")
                #expect(!example.title.isEmpty && !example.summary.isEmpty, "\(example.file)")
                #expect((2...6).contains(example.features.count), "\(example.file)")
                #expect(FileManager.default.fileExists(atPath: Self.directory.appending(path: example.file).path), "\(example.file)")
                listed.insert(example.file)
            }
        }
        let files = try #require(FileManager.default.enumerator(atPath: Self.directory.path))
            .compactMap { $0 as? String }.filter { $0.hasSuffix(".puml") }
        #expect(Set(files) == listed, "every file in the catalogue is listed")
    }

    @Test func everyExampleRenders() async throws {
        let examples = try Self.manifest().types.flatMap(\.examples)
        let sources = try examples.map(Self.source)
        let renderer = PlantUMLRenderer()
        var requests = sources.map { PlantUMLRenderer.Request($0, options: PlantUMLOptions(idPrefix: "catalog")) }
        // Dark mode is checked for the examples marked dark-safe.
        let dark = zip(examples, sources).filter { $0.0.darkSafe }
        requests += dark.map { PlantUMLRenderer.Request($0.1, options: PlantUMLOptions(dark: true, idPrefix: "catalog")) }
        let names = examples.map(\.file) + dark.map { "\($0.0.file) (dark)" }
        let results = try await renderer.render(batch: requests)
        #expect(results.count == names.count)
        for (name, result) in zip(names, results) {
            switch result {
            case .success(let artwork):
                #expect(artwork.pdf.starts(with: Array("%PDF".utf8)), "\(name)")
                #expect(artwork.svg.hasPrefix("<svg") && artwork.size.width > 0 && artwork.size.height > 0, "\(name)")
                #expect(!artwork.svg.contains("Syntax Error") && !artwork.svg.contains("not supported"), "\(name)")
            case .failure(let error):
                Issue.record("\(name): \(error)")
            }
        }
    }
}
#endif
