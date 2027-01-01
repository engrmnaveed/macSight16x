// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// Who may name what records, and what that may name, as closed lists (docs/engineering/architecture.md §17).
///
/// `App/Live` holds the order in which a live run starts, and everything there is made up in tests. Whoever joins it to
/// the app comes past these lists, and shows with that change what each line on them is for.
@Suite(.hangCeiling)
struct LiveWiringSourceTests {
    /// Only the join to the pages can construct a run, its two services or receive its reports.
    private static let naming = ["App/AppDelegate.swift: guard let parts = RealParts.live(wiring) else {"] + [
        "var receive: ((LiveReport) -> Void)?",
        "let owner: LiveWiring<RealParts>",
        "private(set) var report = LiveReport()",
        "_ wiring: VitalsWiring, _ board: AttentionBoard, _ parts: RealParts,",
        "list: (LiveWiring<RealParts>) -> LiveBrowsers",
        "let pages = LivePages(dayHasNewData: { _ in }, status: { delivery.receive?($0) })",
        "owner = LiveWiring(parts: parts, pages: pages)",
        "let record = LiveRecord(owner, wiring: wiring)",
        "report = LiveReport(standing: .over)",
        "private func accept(_ next: LiveReport) {",
        "private func install(_ days: LiveDays?) {",
    ].map { "App/RecordingPages.swift: " + $0 }

    @Test func `the live pages supply the count and hear Glance open`() throws {
        #expect(try SettingsWindowSourceTests.holds(["pages?.join(feed, glance)"], in: "AppDelegate.swift"))
        #expect(try SettingsWindowSourceTests.holds([
            "func join(_ feed: MeterFeed<StatusItemController>, _ glance: GlanceController) {",
            "feed.countAgents { [self] in await count() }",
            "glance.onOpening = { [owner] in Task { await owner.glanceOpens() } }",
            "}",
        ], in: "AppDelegate.swift"))
    }

    @Test func `demo mode gets no opening, lock, sampler, updater check or deletion service`() throws {
        typealias App = SettingsWindowSourceTests
        #expect(try App.lines { $0.contains("var pages: RecordingPages") || $0.contains("self.pages =") } == [
            "AppDelegate.swift: private var pages: RecordingPages?",
            "AppDelegate.swift: self.pages = pages",
            "Live/LiveTelling.swift: self.pages = pages",
            "Live/LiveWiring.swift: self.pages = LiveTelling(pages)",
        ])
        #expect(try App.holds([
            "let wiring = VitalsWiring(demo: demo.map(Self.vitals))",
            "let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)",
            "let pages = wiring.isDemo ? nil : RecordingPages.live(wiring, board)",
            "self.pages = pages",
        ], in: "AppDelegate.swift"))
        #expect(try App.holds([
            "guard !wiring.isDemo else { return nil }",
            "guard let parts = RealParts.live(wiring) else {",
        ], in: "AppDelegate.swift"))
        #expect(try App.holds([
            "feed.start(following: shared.settings)", "if let pages {", "Task { await pages.owner.start() }", "}",
        ], in: "AppDelegate.swift"))
        #expect(try App.lines { line in
            [
                "RecordingPages.live", "RecordingPages(", "owner.start", "OpenCopy(", "SightDatabase.open", "MacApps(",
                "SamplingProvider(", "AppUpdates.ofTheApp", ".sampleDay",
            ].contains { line.contains($0) }
        } == [
            "AppDelegate.swift: let pages = wiring.isDemo ? nil : RecordingPages.live(wiring, board)",
            "AppDelegate.swift: Task { await pages.owner.start() }",
            "AppDelegate.swift: let updates = AppUpdates.ofTheApp(isDemo: wiring.isDemo, now: wiring.now, acts: "
                + "AppUpdates.Acts(",
            "AppDelegate.swift: return RecordingPages(wiring, board, parts, list: { .init($0) })",
            "DemoAgentsFeeds.swift: return AgentsSource(browsers: .sampleDay) { agents.reading(at: $0) }",
            "Live/RealParts+Mac.swift: makeSampler: { .live() }, apps: MacApps(), files: { "
                + "(bytes(\"agents\"), bytes(\"browsers\")) },",
            "Live/RealParts.swift: return try await SightDatabase.open(at: url, onCloseFailure: "
                + "{ failed.withLock { $0 = true } })",
            "Live/RealParts.swift: return try Place(url: url, copy: OpenCopy(beside: url))",
            "Uninstall/UninstallRun.swift: let place = await owner.started.place",
        ])
    }

    @Test func `the app never reads whether an agent replaced another or how many joined`() throws {
        #expect(try SettingsWindowSourceTests.lines {
            $0.contains(".replaced") || $0.contains(".joined") && !$0.contains(".joined(")
        } == [])
    }

    /// The uncalled uninstall parts accept an existing owner.
    private static let uninstall = [
        "private let owner: LiveWiring<RealParts>",
        "init(_ owner: LiveWiring<RealParts>, actions: UninstallActions) async {",
        "private static func current(_ live: isolated LiveWiring<RealParts>) -> Bool {",
        "private static func settled(_ live: isolated LiveWiring<RealParts>, by end: Duration? = nil) async -> Bool {",
        "private static func owed(_ live: isolated LiveWiring<RealParts>, finish: Bool) async -> Observed<Bool> {",
        "private static func end(_ live: isolated LiveWiring<RealParts>, keeping: Bool, by end: Duration) async",
        "let why: LiveStop = keeping ? .uninstallKeepingRecord : .uninstallDeletingRecord",
    ].map { "App/Uninstall/UninstallRun.swift: " + $0 }

    /// The parts used by the owner, including the readers that the tests leave out.
    private static let imports = [
        // The two observable services, and the browser service's panel restricted to one application bundle.
        "import AppKit", "import UniformTypeIdentifiers", "import Observation",
        "import Foundation", "import SightActorsCore", "import SightActorsSessions", "import SightCore",
        "import SightExplain", "import SightFlows", "import SightNet", "import SightPresentation",
        "import SightSampling", "import SightSamplingLive", "import SightStore", "import SightVitals",
        "import Synchronization",
    ]

    private static func files(live isLive: Bool) throws -> [ProductSources.File] {
        let files = try ProductSources.files(in: "App").filter { $0.path.hasPrefix("App/Live/") == isLive }
        try #require(files.count >= (isLive ? 2 : 20))
        return files
    }

    /// The lines of code of a file, without the comments.
    private static func code(_ file: ProductSources.File) throws -> [String] {
        try HoldWindowSourceTests.code(String(file.path.dropFirst("App/".count)))
    }

    /// What `App/Live` declares at the top of its files, so that a new type counts at once.
    private static func declared() throws -> FileScope {
        let scope = try FileScope(files(live: true).map(\.text))
        try #require(scope.types.contains("LiveWiring") && scope.types.contains("LiveParts"))
        return scope
    }

    @Test func `the app names what records on these lines, and on no other`() throws {
        let names = try Self.declared().types
        let found = try Self.files(live: false).flatMap { file in
            try Self.code(file)
                .filter { $0.matches(of: /\w+/).contains { names.contains(String($0.output)) } }
                .map { "\(file.path): \($0)" }
        }
        #expect(found == Self.naming + Self.uninstall)
    }

    /// The list above goes by the names of the types that are declared there. So nothing there can be reached without
    /// one: a function beside the types, or one more of a type of the app's, would start a run on a line that names
    /// nothing of this.
    @Test func `what records can be reached by the name of one of its own types alone`() throws {
        #expect(try Self.declared().reachedWithoutName == [])
    }

    @Test func `what records imports this, and nothing else`() throws {
        let found = try Self.files(live: true).flatMap(Self.code).filter { $0.split(separator: " ").contains("import") }
        #expect(Set(found) == Set(Self.imports))
    }

    /// The updater asks the network once it is started, and only what is on the list of `UpdateTellingSourceTests` may
    /// tell it anything. That list goes by names, so what holds the updates, or one of their events under another name,
    /// must not come in here. A feed of a page is not named either: the pages are told through `LivePages` alone.
    @Test(arguments: ["update", "sparkle", "feed", "handle("])
    func `what records names no part of the updates and no feed`(text: String) throws {
        let found = try Self.files(live: true).flatMap(Self.code).filter {
            $0.replacing(/\bFlowSessionFeed\b/, with: "").lowercased().contains(text)
        }
        #expect(found == [])
    }

    // MARK: The look at the top of a file

    @Test(arguments: [
        "@MainActor enum Live {\n}",
        "@MainActor\nenum Live {\n}",
        "@available(macOS 26, *) @MainActor public final class Live: Sendable {\n}",
        "private nonisolated struct Live<Part: Sendable> {\n}",
        "actor Live {\n}\n\n// extension AppDelegate {\nextension Live: Sendable {\n    func start() {}\n}",
        "protocol Live {}\n\nextension Live where Self: Sendable {\n    var name: String { \"extension {\" } // a }\n}",
    ])
    func `a type and more of it are found, however they are written`(text: String) {
        let scope = FileScope([text])
        #expect(scope.types == ["Live"])
        #expect(scope.reachedWithoutName == [])
    }

    /// Each compiles, and gives the rest of the app a way to start a run without naming a type of `App/Live`.
    @Test(arguments: [
        "extension AppDelegate {",
        "@MainActor extension AppDelegate {",
        "extension Live.Host {",
        "typealias Host = AppDelegate",
        "func startLive() {",
        "@MainActor func startLive() {",
        "    func startLive() {",
        "let live = Live()",
        "@MainActor var live: Live?",
        "infix operator >>>",
        "#if DEBUG",
        "struct Other {}; func startLive() {",
        "import Foundation; func startLive() {",
        "/* */ extension AppDelegate {",
    ])
    func `what can be reached without the name of a type is found`(line: String) {
        let end = line.hasSuffix("{") ? "\n}" : ""
        let scope = FileScope(["struct Live {\n}", "\(line)\(end)"])
        #expect(scope.reachedWithoutName == [line.trimmingCharacters(in: .whitespaces)])
    }

    /// An operator is found by what stands beside it, also where a type declares it.
    @Test(arguments: ["static func >> (host: AppDelegate, live: Int) {}", "static prefix func !(host: AppDelegate) {}"])
    func `an operator inside a type is found`(line: String) {
        #expect(FileScope(["enum Live {\n    \(line)\n}"]).reachedWithoutName == [line])
    }

    /// The scan takes the brace in such a string for one of the code, and the one in the other string for its end. What
    /// stands between them looks as if it were inside a type, and stands at the margin all the same.
    @Test(arguments: ["func startLive() {", "extension AppDelegate {", "let live = Live()"])
    func `what stands at the margin is found, whatever the braces say`(line: String) {
        let end = line.hasSuffix("{") ? "\n}" : ""
        let scope = FileScope(["""
        struct Live {
            let open = #"\\"# + "{"
        }

        \(line)\(end)

        struct Other {
            let close = #"\\"# + "}"
        }
        """])
        #expect(scope.reachedWithoutName == [line])
        #expect(scope.types == ["Live", "Other"])
    }

    @Test func `an extension of a type of another file there is one of its own`() {
        #expect(FileScope(["extension Live {\n}", "struct Live {\n}"]).reachedWithoutName == [])
        #expect(FileScope(["extension Live {\n}"]).reachedWithoutName == ["extension Live {"])
    }
}

/// What some sources declare outside of every brace: the types, and each line that makes something known to others
/// that is not reached by the name of one of these types.
///
/// It takes the lines that it knows and gives back every other one. So a form of Swift that nobody thought of here
/// fails the test, and is not passed over.
struct FileScope {
    /// The types that are declared, by name.
    private(set) var types: Set<String> = []
    private var extended: [(name: String, line: String)] = []
    private var others: [String] = []

    /// The lines by which something is reached without the name of a type that is declared here.
    var reachedWithoutName: [String] {
        others + extended.filter { !types.contains($0.name) }.map(\.line)
    }

    init(_ texts: [String]) {
        for text in texts {
            var depth = 0
            for line in text.split(separator: "\n") {
                // Without what is written in a string or a comment, where a brace or a word declares nothing.
                let code = line.replacing(/"(?:\\.|[^"\\])*"/, with: "\"\"").replacing(/\/\/.*/, with: "")
                    .trimmingCharacters(in: .whitespaces)
                guard !code.isEmpty else { continue }
                // A line at the margin is at the top whatever the braces say: the scan cannot read every string.
                if depth == 0 || !(line.first?.isWhitespace ?? true || code.hasPrefix("}")) {
                    readAtTop(code)
                } else if code.contains(/;|\/\*|"""|\bextension\b|\bfunc\s+[^\w\s`]/.wordBoundaryKind(.simple)) {
                    others.append(code)
                }
                depth += code.count { $0 == "{" } - code.count { $0 == "}" }
            }
            if depth != 0 {
                others.append("the braces are not told apart")
            }
        }
    }

    /// Reads a line that stands outside of every brace.
    private mutating func readAtTop(_ code: String) {
        let words = code.replacing(/^(?:@\w+(?:\([^)]*\))?\s*)+/, with: "")
            .replacing(/^(?:(?:public|package|internal|fileprivate|private|final|indirect|nonisolated)\s+)+/, with: "")
        if code.contains(/;|\/\*|"""/) {
            others.append(code)
        } else if words.isEmpty || words.hasPrefix("import ") {
            // An attribute may stand on a line of its own, and what is imported has a list of its own.
            return
        } else if let type = words.firstMatch(of: /^(?:actor|class|enum|protocol|struct) (\w+)/) {
            types.insert(String(type.output.1))
        } else if let type = words.firstMatch(of: /^extension (\w+)(?!\w|\.)/) {
            extended.append((String(type.output.1), code))
        } else {
            others.append(code)
        }
    }
}
