// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import DiagramKitWeb
import Foundation
import GraphViz
import JavaScriptCore

/// Renders PlantUML diagrams to SVG in JavaScriptCore, from any thread.
///
/// The engine runs the bundled PlantUML (its official JavaScript build) in one
/// long-lived JavaScript context, without WebKit, a DOM, files or network
/// access. Graph diagrams are laid out by Graphviz through Swift-GraphViz, and
/// text is measured with CoreText in the bundled fonts. A lock
/// serializes calls, so one engine can be shared across tasks and threads.
/// Each render reads its source as a fresh engine would: errors and the
/// diagrams rendered before don't change its output.
///
/// ```swift
/// let drawing = try PlantUMLEngine.shared.svg("Alice -> Bob : hello")
/// print(drawing.size, drawing.svg)
/// ```
///
/// Each render has a deadline, ``timeout``. JavaScriptCore can't stop a
/// running script, so a render that misses it is abandoned: the caller gets
/// ``PlantUMLError/engine(_:)`` at once, the engine continues with a fresh
/// JavaScript context, and the abandoned render finishes in the background
/// and is discarded. PlantUML also stops runaway preprocessor loops and
/// recursion itself; see <doc:SecurityAndLimits>.
public final class PlantUMLEngine: @unchecked Sendable {
    /// The engine used by ``PlantUMLRenderer/shared`` and by default renderers.
    public static let shared = PlantUMLEngine()

    /// The default ``timeout``.
    public static let defaultTimeout: Duration = .seconds(10)

    /// How long one render may take, including the wait for earlier renders on this engine.
    public let timeout: Duration

    /// One JavaScript context and the lock that serializes its use. A render that
    /// misses its deadline leaves its slot behind, still locked, and the engine
    /// starts a new one.
    private final class Slot: @unchecked Sendable {
        let lock = NSLock()
        /// Guarded by `lock`.
        var context: JSContext?
        /// Whether text is measured and drawn in the system's handwriting font.
        let handwriting: Bool

        init(handwriting: Bool) { self.handwriting = handwriting }
    }

    private let slotLock = NSLock()
    /// Guarded by `slotLock`.
    private var slot: Slot
    /// Whether this engine lays diagrams out in the system's handwriting font.
    private let handwriting: Bool
    /// Lays out diagrams with the notebook look, in a context of its own,
    /// because PlantUML keeps what it measured. Guarded by `slotLock`.
    private var notebookEngine: PlantUMLEngine?
    /// Slots left behind by renders that missed their deadline. Guarded by `slotLock`.
    private var abandoned: [Slot] = []

    /// The current slot.
    private var currentSlot: Slot {
        slotLock.lock()
        defer { slotLock.unlock() }
        return slot
    }

    /// Replaces `stale` with a new slot, unless that already happened.
    private func abandon(_ stale: Slot) {
        slotLock.lock()
        defer { slotLock.unlock() }
        if slot === stale {
            slot = Slot(handwriting: handwriting)
            // Forget abandoned renders that have finished, so their contexts can be freed.
            abandoned.removeAll { finished in
                guard finished.lock.try() else { return false }
                finished.lock.unlock()
                return true
            }
            abandoned.append(stale)
        }
    }

    /// Blocks until every render that missed its deadline has finished in the
    /// background. Tests call this so an abandoned render doesn't take CPU time
    /// from the renders that follow it.
    func waitForAbandonedRenders() {
        slotLock.lock()
        let stale = abandoned
        abandoned.removeAll()
        slotLock.unlock()
        for slot in stale {
            slot.lock.lock()
            slot.lock.unlock()
        }
    }

    /// One render's claim on a slot, shared by the caller and the engine thread.
    ///
    /// The caller cancels it when the deadline passes. A render that was still
    /// waiting for a slot then never starts, and only a render that was running
    /// leaves its slot behind, so a render that merely waited doesn't make the
    /// engine load PlantUML again.
    private final class Ticket: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var slot: Slot?

        /// Records that the render runs in `slot`; false once the caller gave up.
        func start(in slot: Slot) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !cancelled else { return false }
            self.slot = slot
            return true
        }

        /// Gives up the render and returns the slot it runs in, if it started.
        func cancel() -> Slot? {
            lock.lock()
            defer { lock.unlock() }
            cancelled = true
            return slot
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    /// Thrown on the engine thread when the caller gave up before the render started.
    private struct Cancelled: Error {}

    /// Locks the current slot for `ticket` and returns it. A slot that is left
    /// behind while this waits for it is skipped, so the render moves to the new one.
    private func acquireSlot(for ticket: Ticket) throws -> Slot {
        while true {
            let slot = currentSlot
            guard slot.lock.lock(before: Date(timeIntervalSinceNow: 0.05)) else {
                if ticket.isCancelled { throw Cancelled() }
                continue
            }
            guard slot === currentSlot else {
                slot.lock.unlock()
                continue
            }
            guard ticket.start(in: slot) else {
                slot.lock.unlock()
                throw Cancelled()
            }
            return slot
        }
    }

    /// The scripts evaluated in order when the context is created.
    static let scripts = ["prelude.js", "plantuml/plantuml.js", "host.js"]
    /// Data scripts the engine may load on demand: themes, OpenIconic icons and emoji.
    static let bundledLibraries: Set<String> = ["themes.js", "openiconic.js", "emoji.js"]
    /// The most timer callbacks one render may run.
    static let maximumSteps = 1_000_000

    /// Creates an engine with its own JavaScript context, created on first use.
    /// - Parameter timeout: How long one render may take; ``defaultTimeout`` by default.
    public convenience init(timeout: Duration = PlantUMLEngine.defaultTimeout) {
        self.init(timeout: timeout, handwriting: false)
    }

    private init(timeout: Duration, handwriting: Bool) {
        self.timeout = timeout
        self.handwriting = handwriting
        slot = Slot(handwriting: handwriting)
    }

    /// The engine that lays out diagrams with `look`, created on first use.
    private func engine(for look: DiagramLook) -> PlantUMLEngine {
        guard look == .notebook, !handwriting, PlantUMLFonts.notebookVectorFonts != nil else { return self }
        slotLock.lock()
        defer { slotLock.unlock() }
        if let notebookEngine { return notebookEngine }
        let engine = PlantUMLEngine(timeout: timeout, handwriting: true)
        notebookEngine = engine
        return engine
    }

    /// Renders a diagram as SVG.
    ///
    /// A source without an `@start…` line is treated as a UML diagram. The SVG
    /// is deterministic: the same source, options and bundled versions give the
    /// same bytes, whatever the engine rendered before.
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
        let ticket = Ticket()
        _ = try? Self.onLargeStack(timeout: .seconds(60)) { [self] in
            let slot = try acquireSlot(for: ticket)
            defer { slot.lock.unlock() }
            _ = try Self.loadedContext(in: slot)
        }
        _ = ticket.cancel()
    }

    /// Renders a validated job.
    func render(_ job: PlantUMLRenderer.Job) throws -> PlantUMLSVG {
        let drawing = try engine(for: job.options.look).layout(job)
        guard job.options.look == .notebook else { return drawing }
        do {
            return PlantUMLSVG(svg: try WebNotebook.shared.svg(drawing.svg), size: drawing.size)
        } catch {
            throw PlantUMLError.engine(String(describing: error))
        }
    }

    /// Renders a validated job with exact lines, in this engine's fonts.
    private func layout(_ job: PlantUMLRenderer.Job) throws -> PlantUMLSVG {
        let ticket = Ticket()
        let output: Output
        do {
            output = try Self.onLargeStack(timeout: timeout) { [self] in
                let slot = try acquireSlot(for: ticket)
                defer { slot.lock.unlock() }
                return try Self.run(job, in: slot)
            }
        } catch is TimedOut {
            if let slot = ticket.cancel() { abandon(slot) }
            throw PlantUMLError.engine("The render took longer than \(timeout)")
        }
        return try Self.result(of: output, for: job)
    }

    /// What the engine returned for one render, read while its slot was locked.
    enum Output: Sendable {
        /// The engine reported an error instead of an image.
        case failure(String)
        /// An image, after the output check: the normalized SVG and what it shows.
        case image(svg: String, outcome: Result<SVGInspection.Outcome, PlantUMLError>)
    }

    /// The message for every drawing over ``PlantUMLOptions/maximumDimension``,
    /// whether PlantUML, Graphviz or the output check finds it.
    static let tooLargeMessage = "The diagram is too large: it is larger than \(Int(PlantUMLOptions.maximumDimension)) points"

    /// Turns the engine's output into a drawing or the error for `job`.
    static func result(of output: Output, for job: PlantUMLRenderer.Job) throws -> PlantUMLSVG {
        switch output {
        case .failure(let failure):
            // PlantUML's own size check: "Diagram too large for browser rendering: W×H (max …)".
            if failure.contains("Diagram too large") {
                throw PlantUMLError.parse(PlantUMLDiagnostic(message: tooLargeMessage))
            }
            if let diagnostic = PlantUMLSource.diagnose(engineFailure: failure, in: job.prepared) {
                throw PlantUMLError.parse(diagnostic)
            }
            throw PlantUMLError.engine(cleaned(failure))
        case .image(let svg, let outcome):
            switch outcome {
            case .failure(let error):
                throw error
            case .success(.syntaxError(let line, let message)):
                let sourceLine = line.map { $0 - job.prepared.addedLines }.flatMap { $0 >= 1 ? $0 : nil }
                throw PlantUMLError.parse(PlantUMLDiagnostic(message: message, line: sourceLine))
            case .success(.crash(let cause)):
                // Graphviz refuses graphs over its limits; PlantUML reports that as a crash.
                let message = cleaned(cause.replacingOccurrences(of: "java.io.IOException: ", with: ""))
                if message.localizedCaseInsensitiveContains("larger than") {
                    throw PlantUMLError.parse(PlantUMLDiagnostic(message: tooLargeMessage))
                }
                if message.contains("Rejected graph") {
                    throw PlantUMLError.parse(PlantUMLDiagnostic(message: message))
                }
                if let diagnostic = PlantUMLSource.diagnose(engineFailure: cause, in: job.prepared) {
                    throw PlantUMLError.parse(diagnostic)
                }
                throw PlantUMLError.engine(message)
            case .success(.unsupported(let directive)):
                throw PlantUMLError.parse(PlantUMLSource.diagnose(unsupportedDirective: directive, in: job.prepared))
            case .success(.drawing(let width, let height)):
                guard width <= PlantUMLOptions.maximumDimension, height <= PlantUMLOptions.maximumDimension else {
                    throw PlantUMLError.parse(PlantUMLDiagnostic(message: tooLargeMessage))
                }
                return PlantUMLSVG(svg: svg, size: CGSize(width: width, height: height))
            }
        }
    }

    /// Runs the engine in `slot` and reads its result. Call with `slot.lock` held.
    ///
    /// A Java exception can leave PlantUML's static state half-changed, so after
    /// any engine error, crash image or JavaScript exception the context is
    /// dropped and the next render starts from a fresh one. This happens before
    /// the lock is released, so no other render can run in the old context.
    private static func run(_ job: PlantUMLRenderer.Job, in slot: Slot) throws -> Output {
        let output: Output
        do {
            output = try evaluate(job, in: slot)
        } catch {
            slot.context = nil
            throw error
        }
        switch output {
        case .failure, .image(_, .success(.crash)):
            slot.context = nil
        case .image:
            break
        }
        return output
    }

    /// Runs one render in the slot's context. Call with `slot.lock` held.
    private static func evaluate(_ job: PlantUMLRenderer.Job, in slot: Slot) throws -> Output {
        let context = try loadedContext(in: slot)
        guard let function = context.objectForKeyedSubscript("plantumlRender"), !function.isUndefined else {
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
            guard steps <= Self.maximumSteps else { throw PlantUMLError.engine("The render didn't complete") }
            let ran = context.evaluateScript("__runTimer()")?.toBool() ?? false
            if let exception = context.exception {
                context.exception = nil
                throw PlantUMLError.engine(exception.toString() ?? "JavaScript exception")
            }
            idle = ran ? 0 : idle + 1
            if idle > 8 { throw PlantUMLError.engine("The render stopped without a result") }
        }
        guard let value = state.objectForKeyedSubscript("result")?.toDictionary() as? [String: Any] else {
            throw PlantUMLError.engine("The render returned no result")
        }
        if let failure = value["failure"] as? String { return .failure(failure) }
        guard let raw = value["svg"] as? String, !raw.isEmpty else { throw PlantUMLError.engine("No SVG in the result") }
        let svg = PlantUMLFonts.drawable(SVGInspection.normalizeFonts(raw, handwriting: slot.handwriting))
        return .image(svg: svg, outcome: SVGInspection.inspect(svg))
    }

    /// The stack size of the thread that runs the engine. PlantUML's layout code
    /// recurses deeply on large diagrams, and the threads of Swift concurrency and
    /// test runners have small stacks, so the result would otherwise depend on the
    /// calling thread.
    static let stackSize = 64 << 20

    /// Thrown by ``onLargeStack(timeout:_:)`` when `body` misses the deadline.
    struct TimedOut: Error {}

    /// Runs `body` on a new thread with ``stackSize`` and waits for it, at most `timeout`.
    ///
    /// When the deadline passes, the thread keeps running until `body` returns,
    /// and its result is discarded.
    static func onLargeStack<T>(timeout: Duration, _ body: @escaping @Sendable () throws -> T) throws -> T {
        let box = ResultBox<T>()
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            let result = Result { try body() }
            box.set(result)
            done.signal()
        }
        thread.stackSize = stackSize
        thread.name = "PlantUMLEngine"
        thread.start()
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        guard done.wait(timeout: .now() + seconds) == .success, let result = box.get() else { throw TimedOut() }
        return try result.get()
    }

    /// Call with `slot.lock` held.
    private static func loadedContext(in slot: Slot) throws -> JSContext {
        if let context = slot.context { return context }
        let created: JSContext? = JSContext()
        guard let context = created else { throw PlantUMLError.engine("Unable to create a JavaScript context") }
        let handwriting = slot.handwriting
        let measure: @convention(block) (String, String) -> [Double] = { font, text in
            handwriting ? TextMeasurer.handwritingMetrics(of: text, font: font) : TextMeasurer.metrics(of: text, font: font)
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
        // DiagramKitWeb's shared DOM, measured with the bundled fonts through `__measureText` above.
        do {
            try WebDOM.install(in: context)
        } catch {
            throw PlantUMLError.engine("Loading dom.js: \(error)")
        }
        for path in Self.scripts {
            guard Self.evaluate(path, in: context) else {
                let reason = context.exception?.toString() ?? "the script is missing"
                throw PlantUMLError.engine("Loading \(path): \(reason)")
            }
        }
        slot.context = context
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

/// Carries a result from the engine thread to the waiting caller.
private final class ResultBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<T, any Error>?

    func set(_ value: Result<T, any Error>) {
        lock.lock()
        result = value
        lock.unlock()
    }

    func get() -> Result<T, any Error>? {
        lock.lock()
        defer { lock.unlock() }
        return result
    }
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
