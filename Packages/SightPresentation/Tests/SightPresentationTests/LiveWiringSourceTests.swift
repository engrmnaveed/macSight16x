// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// Who may name what records, and what that may name, as closed lists (docs/engineering/architecture.md §17).
///
/// `App/Live` holds the order in which a live run starts, and everything there is made up in tests. Whoever joins it to
/// the app comes past these lists, and shows with that change what each line on them is for.
struct LiveWiringSourceTests {
    /// Every line of the app outside `App/Live` that names something declared there. There is none: nothing in the app
    /// can start a live run yet.
    private static let naming: [String] = []

    /// What a file in `App/Live` imports. A provider, the store and the pipeline come with the change that joins them.
    private static let imports = ["import Foundation", "import Synchronization"]

    private static func files(live isLive: Bool) throws -> [ProductSources.File] {
        let files = try ProductSources.files(in: "App").filter { $0.path.hasPrefix("App/Live/") == isLive }
        try #require(files.count >= (isLive ? 2 : 20))
        return files
    }

    /// The lines of code of a file, without the comments.
    private static func code(_ file: ProductSources.File) throws -> [String] {
        try HoldWindowSourceTests.code(String(file.path.dropFirst("App/".count)))
    }

    /// The names of the types that `App/Live` declares at the top of a file, so that a new one counts at once.
    private static func names() throws -> Set<String> {
        let declaration = /^(?:\w+ )*(?:actor|class|enum|protocol|struct|typealias) (\w+)/
        let names = try files(live: true)
            .flatMap { $0.text.split(separator: "\n") }
            .compactMap { $0.firstMatch(of: declaration)?.output.1 }
        try #require(names.contains("LiveWiring") && names.contains("LiveParts"))
        return Set(names.map(String.init))
    }

    @Test func `the app names what records on these lines, and on no other`() throws {
        let names = try Self.names()
        let found = try Self.files(live: false).flatMap { file in
            try Self.code(file)
                .filter { $0.matches(of: /\w+/).contains { names.contains(String($0.output)) } }
                .map { "\(file.path): \($0)" }
        }
        #expect(found == Self.naming)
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
        let found = try Self.files(live: true).flatMap(Self.code).filter { $0.lowercased().contains(text) }
        #expect(found == [])
    }
}
