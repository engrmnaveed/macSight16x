// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI
import SwiftUI
import Testing

/// The keys that the help names, against those the app answers (docs/engineering/views.md §21.2). The pages' other
/// names are compared in `SightPresentation`, whose tests can't read a shortcut: they may not import SwiftUI.
@MainActor
struct HelpKeysTests {
    /// How the help writes a key of the View menu.
    private static func name(_ command: DepthCommand) throws -> String {
        try #require(command.shortcut.modifiers == .command)
        let names: [Character: String] = ["+": "Command-plus", "-": "Command-minus"]
        return try #require(names[command.shortcut.key.character], "the help names another key")
    }

    /// What the paragraphs and the tables of every page say.
    private static var texts: [String] {
        HelpWindowOfEveryPage.pages.pages.flatMap(\.sections).flatMap(\.blocks).flatMap { block -> [String] in
            switch block {
            case let .text(words): [words]
            case let .row(name, text): [name, text]
            case .place, .openDownloadPage: []
            }
        }
    }

    @Test func `the keys for more detail and for less are those of the View menu`() throws {
        let (more, less) = try (Self.name(.deeper), Self.name(.shallower))
        #expect(Self.texts.count { $0.hasPrefix("Press \(more) for more detail here, and \(less) for less.") } == 1)
    }

    /// A key that a page comes to name needs a check like the one above.
    @Test func `the help names no other key`() {
        let words = Self.texts.flatMap { $0.split { !$0.isLetter && $0 != "-" } }
        #expect(words.filter { $0.hasPrefix("Command") || $0 == "Escape" } == ["Command-plus", "Command-minus"])
    }
}
