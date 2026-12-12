// SPDX-License-Identifier: Apache-2.0
import SwiftUI

/// A SwiftUI view that displays a PlantUML diagram as vector artwork.
///
/// By default, the view uses ``PlantUMLRenderer/shared`` and follows the
/// environment's color scheme with PlantUML's dark mode. It fits the diagram
/// to the available space without enlarging it past its size; use
/// ``resizable()`` to permit upscaling. While rendering, it shows a progress
/// indicator; on failure, it displays the source and an explanation.
///
/// The context menu offers **Show Source** and **Copy Source**. VoiceOver reads
/// the diagram's `title`, when it has one.
///
/// ```swift
/// PlantUMLView("""
///     Alice -> Bob : request
///     Bob --> Alice : response
///     """)
/// ```
public struct PlantUMLView: View {
    private let source: String
    private let renderer: PlantUMLRenderer
    private let fixedOptions: PlantUMLOptions?
    private var allowsUpscaling = false
    private var renderAction: (@MainActor (Result<Artwork, any Error>) -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.plantUMLRenderer) private var environmentRenderer
    @State private var state: Phase = .rendering
    @State private var showSource = false

    /// What the view shows: progress, the artwork, or the source with a reason.
    enum Phase { case rendering, ready(Artwork), failed(String) }

    /// Creates a diagram view.
    /// - Parameters:
    ///   - source: The diagram in PlantUML's language.
    ///   - renderer: The renderer to use. With the default, the shared renderer,
    ///     the view uses the renderer set with `.plantUMLRenderer(_:)`, if any.
    ///   - options: Fixed render options, or `nil` for the default options with
    ///     dark mode following the color scheme.
    public init(_ source: String, renderer: PlantUMLRenderer = .shared, options: PlantUMLOptions? = nil) {
        self.source = source
        self.renderer = renderer
        self.fixedOptions = options
    }

    /// Allows the diagram to scale beyond its size when space is available.
    ///
    /// The diagram keeps its aspect ratio and is fitted within the proposed size.
    /// Without this modifier it only scales down.
    public func resizable() -> PlantUMLView {
        var view = self
        view.allowsUpscaling = true
        return view
    }

    /// Observes the artwork or error produced when an input is rendered.
    ///
    /// The action also runs when the result comes from a cache. It runs on the
    /// main actor and isn't called for a cancelled render.
    /// - Parameter action: A handler for the current render result.
    /// - Returns: A view that reports subsequent render results.
    public func onRender(_ action: @escaping @MainActor (Result<Artwork, any Error>) -> Void) -> PlantUMLView {
        var view = self
        view.renderAction = action
        return view
    }

    /// The initializer's renderer, or the environment's when the initializer used the shared one.
    private var activeRenderer: PlantUMLRenderer {
        renderer === PlantUMLRenderer.shared ? (environmentRenderer ?? renderer) : renderer
    }

    /// The fixed options, or the defaults with dark mode for the color scheme.
    private var options: PlantUMLOptions {
        fixedOptions ?? PlantUMLOptions(dark: colorScheme == .dark)
    }

    /// Restarts the render task when the source, options or renderer change.
    private struct RenderID: Equatable {
        let source: String
        let options: PlantUMLOptions
        let renderer: ObjectIdentifier
    }

    /// The view's content and interaction behavior.
    public var body: some View {
        Group {
            if showSource {
                sourceView(note: nil)
            } else {
                switch state {
                case .rendering:
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 80)
                case .ready(let artwork):
                    ArtworkCanvas(artwork: artwork, allowsUpscaling: allowsUpscaling)
                case .failed(let reason):
                    sourceView(note: reason)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .contextMenu {
            Button(showSource ? "Show Rendered" : "Show Source") { showSource.toggle() }
            Button("Copy Source") { copy(source) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Diagram"))
        .accessibilityValue(Text(PlantUMLSource.title(of: source) ?? ""))
        .task(id: RenderID(source: source, options: options, renderer: ObjectIdentifier(activeRenderer))) { await render() }
    }

    private func sourceView(note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(source).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            if let note {
                Label(note, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Shows a cached result immediately, otherwise renders and applies the result.
    private func render() async {
        guard !Task.isCancelled else { return }
        let options = self.options
        let renderer = activeRenderer
        if let hit = renderer.cached(source, options: options) { apply(hit); return }
        state = .rendering
        do {
            let artwork = try await renderer.render(source, options: options)
            guard !Task.isCancelled else { return }
            apply(.success(artwork))
        } catch {
            guard !Task.isCancelled else { return }
            apply(.failure(error))
        }
    }

    /// Updates the phase and reports the result to the `onRender` handler.
    private func apply(_ result: Result<Artwork, any Error>) {
        switch result {
        case .success(let artwork): state = .ready(artwork)
        case .failure(PlantUMLError.parse(let diagnostic)): state = .failed(diagnostic.description)
        case .failure(PlantUMLError.tooLong): state = .failed("Diagram too long to render")
        case .failure(PlantUMLError.invalidOptions(let message)): state = .failed(message)
        case .failure: state = .failed("Diagram could not be rendered")
        }
        renderAction?(result)
    }

    /// Copies text to the platform pasteboard.
    private func copy(_ text: String) {
        #if canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
