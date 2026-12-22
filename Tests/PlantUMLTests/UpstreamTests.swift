// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import CryptoKit
import Foundation
@testable import PlantUML
import Testing

/// The bundled engine and fonts agree with Upstream.json, and the licences are in place.
@Suite struct Upstream {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func sha256(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    @Test func bundledFilesMatchTheManifest() throws {
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: Self.root.appending(path: "Upstream.json"))) as? [String: Any])
        let package = try #require(manifest["package"] as? [String: String])
        #expect(package["name"] == "@plantuml/core" && package["version"] == PlantUMLRenderer.plantUMLVersion)
        let resources = Self.root.appending(path: "Sources/PlantUML/Resources")
        let files = try #require(manifest["files"] as? [String: String])
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: resources.appending(path: "plantuml").path)) == Set(files.keys))
        for (path, sha) in files { #expect(try Self.sha256(resources.appending(path: "plantuml/\(path)")) == sha, "\(path)") }
        var fonts = try #require((manifest["fonts"] as? [String: Any])?["files"] as? [String: String])
        fonts.merge(try #require((manifest["symbolFonts"] as? [String: Any])?["files"] as? [String: String])) { $1 }
        #expect(Set(fonts.keys) == Set(PlantUMLFonts.Face.allCases.map(\.file)))
        for (path, sha) in fonts { #expect(try Self.sha256(resources.appending(path: "fonts/\(path)")) == sha, "\(path)") }
        #expect(PlantUMLEngine.scripts.allSatisfy { PlantUMLEngine.resource($0) != nil })
        #expect(PlantUMLEngine.bundledLibraries.allSatisfy { PlantUMLEngine.resource("plantuml/\($0)") != nil })
    }

    @Test func licencesArePresent() throws {
        let licenses = Self.root.appending(path: "Licenses")
        let plantuml = try String(contentsOf: licenses.appending(path: "PlantUML-LICENSE.txt"), encoding: .utf8)
        #expect(plantuml.contains("under the terms of the MIT License"))
        let fonts = try String(contentsOf: licenses.appending(path: "Liberation-Fonts-OFL.txt"), encoding: .utf8)
        #expect(fonts.contains("SIL OPEN FONT LICENSE Version 1.1"))
        let notices = try String(contentsOf: licenses.appending(path: "THIRD-PARTY.md"), encoding: .utf8)
        #expect(notices.contains("@plantuml/core") && notices.contains(PlantUMLRenderer.plantUMLVersion))
        #expect(notices.contains("Twemoji") && notices.contains("CC-BY-4.0"))
        let notice = try String(contentsOf: Self.root.appending(path: "NOTICE"), encoding: .utf8)
        #expect(notice.contains("PlantUML") && notice.contains("Liberation") && notice.contains("DejaVu"))
        let symbols = try String(contentsOf: licenses.appending(path: "DejaVu-Fonts-LICENSE.txt"), encoding: .utf8)
        #expect(symbols.contains("Bitstream Vera") && notices.contains("DejaVu Sans"))
    }
}
#endif
