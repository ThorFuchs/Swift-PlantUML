// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import GraphViz
import JavaScriptCore

/// Renders PlantUML diagrams to SVG in JavaScriptCore, from any thread.
///
/// The engine runs the bundled PlantUML (its official JavaScript build) in one
/// long-lived JavaScript context, without WebKit, a DOM, files or network
/// access. Graph diagrams are laid out by Graphviz through Swift-GraphViz, and
/// text is measured with CoreText in the bundled Liberation fonts. A lock
/// serializes calls, so one engine can be shared across tasks and threads.
///
/// ```swift
/// let drawing = try PlantUMLEngine.shared.svg("Alice -> Bob : hello")
/// print(drawing.size, drawing.svg)
/// ```
///
/// JavaScriptCore has no execution deadline. PlantUML stops runaway
/// preprocessor loops and recursion itself, and ``PlantUMLRenderer/maximumSourceLength``
/// bounds the rest; see <doc:SecurityAndLimits>.
public final class PlantUMLEngine: @unchecked Sendable {
    /// The engine used by ``PlantUMLRenderer/shared`` and by default renderers.
    public static let shared = PlantUMLEngine()

    private let lock = NSLock()
    /// Guarded by `lock`.
    private var context: JSContext?

    /// The scripts evaluated in order when the context is created.
    static let scripts = ["prelude.js", "plantuml/plantuml.js", "host.js"]
    /// Data scripts the engine may load on demand: themes, OpenIconic icons and emoji.
    static let bundledLibraries: Set<String> = ["themes.js", "openiconic.js", "emoji.js"]
    /// The most timer callbacks one render may run.
    static let maximumSteps = 1_000_000

    /// Creates an engine with its own JavaScript context, created on first use.
    public init() {}

    /// Renders a diagram as SVG.
    ///
    /// A source without an `@start…` line is treated as a UML diagram. The SVG
    /// is deterministic: the same source, options and bundled versions give the same bytes.
    /// - Parameters:
    ///   - source: The diagram in PlantUML's language.
    ///   - options: The render options.
    /// - Returns: The SVG and its size in points.
    /// - Throws: ``PlantUMLError``.
    public func svg(_ source: String, options: PlantUMLOptions = PlantUMLOptions()) throws -> PlantUMLSVG {
        try render(PlantUMLRenderer.Job(PlantUMLRenderer.Request(source, options: options)))
    }

    /// Loads PlantUML ahead of the first diagram. Failures are reported by the next render.
    func prewarm() {
        lock.lock()
        defer { lock.unlock() }
        _ = try? loadedContext()
    }

    /// Releases the JavaScript context; the next render creates a new one.
    func unload() {
        lock.lock()
        defer { lock.unlock() }
        context = nil
    }

    /// Renders a validated job.
    func render(_ job: PlantUMLRenderer.Job) throws -> PlantUMLSVG {
        let value = try Self.onLargeStack { try self.run(job) }
        if let failure = value["failure"] as? String {
            if failure.localizedCaseInsensitiveContains("too large") {
                throw PlantUMLError.parse(PlantUMLDiagnostic(message: Self.cleaned(failure)))
            }
            throw PlantUMLError.engine(Self.cleaned(failure))
        }
        guard let raw = value["svg"] as? String, !raw.isEmpty else { throw PlantUMLError.engine("No SVG in the result") }
        let svg = SVGInspection.normalizeFonts(raw)
        switch SVGInspection.inspect(svg) {
        case .failure(let error):
            throw error
        case .success(.syntaxError(let line, let message)):
            let sourceLine = line.map { $0 - job.prepared.addedLines }.flatMap { $0 >= 1 ? $0 : nil }
            throw PlantUMLError.parse(PlantUMLDiagnostic(message: message, line: sourceLine))
        case .success(.crash(let cause)):
            // Graphviz refuses graphs over its limits; PlantUML reports that as a crash.
            let message = Self.cleaned(cause.replacingOccurrences(of: "java.io.IOException: ", with: ""))
            if message.contains("Rejected graph") || message.localizedCaseInsensitiveContains("larger than") {
                throw PlantUMLError.parse(PlantUMLDiagnostic(message: message))
            }
            throw PlantUMLError.engine(message)
        case .success(.drawing(let width, let height)):
            guard width <= PlantUMLOptions.maximumDimension, height <= PlantUMLOptions.maximumDimension else {
                throw PlantUMLError.parse(PlantUMLDiagnostic(message: "The diagram is larger than \(Int(PlantUMLOptions.maximumDimension)) points"))
            }
            return PlantUMLSVG(svg: svg, size: CGSize(width: width, height: height))
        }
    }

    /// Runs the engine and returns its result object.
    private func run(_ job: PlantUMLRenderer.Job) throws -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        let context = try loadedContext()
        guard let function = context.objectForKeyedSubscript("plantumlRender"), !function.isUndefined else {
            self.context = nil
            throw PlantUMLError.engine("plantumlRender is missing")
        }
        let options: [String: Any] = [
            "dark": job.options.dark,
            "idPrefix": job.idPrefix,
            "maximumDimension": PlantUMLOptions.maximumDimension,
        ]
        let state: JSValue? = function.call(withArguments: [job.prepared.text, options])
        if let exception = context.exception {
            context.exception = nil
            throw PlantUMLError.engine(exception.toString() ?? "JavaScript exception")
        }
        guard let state else { throw PlantUMLError.engine("The render didn't start") }
        // JavaScriptCore runs promise jobs whenever a call from the host returns, so each step
        // runs one timer and everything it queued.
        var steps = 0
        var idle = 0
        while state.objectForKeyedSubscript("done")?.toBool() != true {
            steps += 1
            guard steps <= Self.maximumSteps else {
                self.context = nil
                throw PlantUMLError.engine("The render didn't complete")
            }
            let ran = context.evaluateScript("__runTimer()")?.toBool() ?? false
            if let exception = context.exception {
                context.exception = nil
                self.context = nil
                throw PlantUMLError.engine(exception.toString() ?? "JavaScript exception")
            }
            idle = ran ? 0 : idle + 1
            if idle > 8 {
                self.context = nil
                throw PlantUMLError.engine("The render stopped without a result")
            }
        }
        guard let value = state.objectForKeyedSubscript("result")?.toDictionary() as? [String: Any] else {
            throw PlantUMLError.engine("The render returned no result")
        }
        return value
    }

    /// The stack size of the thread that runs the engine. PlantUML's layout code
    /// recurses deeply on large diagrams, and the threads of Swift concurrency and
    /// test runners have small stacks, so the result would otherwise depend on the
    /// calling thread.
    static let stackSize = 64 << 20

    /// Runs `body` on a new thread with ``stackSize`` and waits for it.
    static func onLargeStack<T>(_ body: @escaping @Sendable () throws -> T) throws -> T {
        let box = ResultBox<T>()
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.result = Result { try body() }
            done.signal()
        }
        thread.stackSize = stackSize
        thread.name = "PlantUMLEngine"
        thread.start()
        done.wait()
        return try box.result!.get()
    }

    /// Call with `lock` held.
    private func loadedContext() throws -> JSContext {
        if let context { return context }
        let created: JSContext? = JSContext()
        guard let context = created else { throw PlantUMLError.engine("Unable to create a JavaScript context") }
        let measure: @convention(block) (String, String) -> [Double] = { font, text in
            TextMeasurer.metrics(of: text, font: font)
        }
        let graphviz: @convention(block) (String, String) -> [String: String] = { dot, engine in
            Self.layout(dot, engine: engine)
        }
        let loadBundled: @convention(block) (String) -> Bool = { [weak context] name in
            guard let context, Self.bundledLibraries.contains(name) else { return false }
            if Self.evaluate("plantuml/" + name, in: context) { return true }
            context.exception = nil
            return false
        }
        context.setObject(measure, forKeyedSubscript: "__measureText" as NSString)
        context.setObject(graphviz, forKeyedSubscript: "__graphviz" as NSString)
        context.setObject(loadBundled, forKeyedSubscript: "__loadBundled" as NSString)
        for path in Self.scripts {
            guard Self.evaluate(path, in: context) else {
                let reason = context.exception?.toString() ?? "the script is missing"
                throw PlantUMLError.engine("Loading \(path): \(reason)")
            }
        }
        self.context = context
        return context
    }

    /// Evaluates a bundled script; returns whether it loaded without an exception.
    private static func evaluate(_ path: String, in context: JSContext) -> Bool {
        guard let url = resource(path), let script = try? String(contentsOf: url, encoding: .utf8) else { return false }
        context.evaluateScript(script, withSourceURL: url)
        return context.exception == nil
    }

    /// Lays out PlantUML's generated DOT with Swift-GraphViz.
    static func layout(_ dot: String, engine: String) -> [String: String] {
        do {
            let layout = GraphvizLayout(rawValue: engine) ?? .dot
            return ["svg": try GraphvizEngine().svg(dot, options: GraphvizOptions(layout: layout)).svg]
        } catch {
            return ["error": "Graphviz: \(error)"]
        }
    }

    /// Strips the Java exception prefixes the engine puts before a message.
    static func cleaned(_ message: String) -> String {
        var text = message
        for prefix in ["java.lang.RuntimeException: ", "(JavaScript) ", "Error: "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        return text
    }

    static func resource(_ path: String) -> URL? {
        let url = Bundle.module.resourceURL?.appending(path: path)
        return url.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }
}

/// Carries a result from the engine thread to the waiting caller; the semaphore orders the accesses.
private final class ResultBox<T>: @unchecked Sendable {
    var result: Result<T, any Error>?
}

/// A diagram drawn as SVG, with its size.
public struct PlantUMLSVG: Equatable, Sendable {
    /// A standalone `svg` element. Links, the embedded source and external
    /// references are removed; text uses Liberation Sans or Liberation Mono.
    public let svg: String
    /// The drawing's size in points.
    public let size: CGSize

    /// Creates a drawing from SVG and its size.
    /// - Parameters:
    ///   - svg: The SVG markup.
    ///   - size: The size in points.
    public init(svg: String, size: CGSize) {
        self.svg = svg
        self.size = size
    }
}
