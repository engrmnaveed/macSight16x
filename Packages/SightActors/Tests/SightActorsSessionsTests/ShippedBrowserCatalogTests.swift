// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
import Testing

/// Sight's own list of browsers, as the file in the repository states it: the browsers it is to know by itself
/// (`../decisions.md` #190) and what shows web pages inside other apps (#158), each fact in the form it was read in.
///
/// That the file is the one its digest was written for is held with every other's (`ShippedRegistryTests`).
@Suite("Sight's own list of browsers")
struct ShippedBrowserCatalogTests {
    private static func shipped() throws -> BrowserCatalog {
        let choice = try DataFileChooser.choose(
            BrowserCatalog.self,
            bundledBytes: Repository.bytes(CompiledDigests.browsers.file),
            compiledDigest: CompiledDigests.browsers,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )
        #expect(choice.outcome == .bundled)
        return try #require(choice.inUse?.file)
    }

    /// A text that holds these characters and no other, and at least one.
    private static func isMade(_ text: ObservedString, of allowed: (Character) -> Bool) -> Bool {
        !text.isTruncated && !text.untrusted.isEmpty
            && text.untrusted.allSatisfy { $0.isASCII && allowed($0) }
    }

    @Test func `it lists the seven browsers, and what shows web pages inside other apps`() throws {
        let entries = try Self.shipped().entries

        #expect(entries.filter { $0.kind == .browser }.map(\.name.untrusted) == [
            "Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave", "Arc", "Opera",
        ])
        #expect(entries.filter { $0.kind == .webViews }.map(\.name.untrusted) == ["Web pages inside other apps"])
    }

    /// The form is asked for here without the reader's own rules.
    @Test func `every program has the form of what the probe reads`() throws {
        for entry in try Self.shipped().entries {
            for program in entry.programs {
                if let team = program.team {
                    #expect(team.untrusted.count == 10)
                    #expect(Self.isMade(team) { $0.isUppercase || $0.isNumber }, "\(entry.name.untrusted)")
                }
                #expect(
                    Self.isMade(program.signingIdentifier) { $0.isLetter || $0.isNumber || ".-_".contains($0) },
                    "\(entry.name.untrusted)"
                )
                #expect(!program.fileNames.isEmpty)
                for name in program.fileNames {
                    #expect(Self.isMade(name) { $0 != "/" }, "\(entry.name.untrusted)")
                }
            }
        }
    }

    @Test func `only what comes with macOS has no team, and any other browser has one for all its programs`() throws {
        for entry in try Self.shipped().entries {
            let teams = Set(entry.programs.map(\.team))
            let isOfMacOS = entry.kind == .webViews || entry.name.untrusted == "Safari"

            #expect(teams.count == 1, "\(entry.name.untrusted)")
            #expect(teams.contains(nil) == isOfMacOS, "\(entry.name.untrusted)")
        }
    }

    // The next two are no copy of the file. They hold what is regular in it, so that a letter that was changed and a
    // program that does not belong are seen, and an entry that breaks the rule for a reason is named here by hand.

    @Test func `what is part of macOS is Apple's by its identifier, which ends in its file's name`() throws {
        for program in try Self.shipped().entries.flatMap(\.programs) where program.team == nil {
            let identifier = program.signingIdentifier.untrusted
            #expect(identifier.hasPrefix("com.apple."), "\(identifier)")
            for name in program.fileNames.map(\.untrusted) {
                #expect(identifier == name || identifier.hasSuffix("." + name), "\(identifier)")
            }
        }
    }

    /// A maker's team also signs programs that are no part of the browser, as an updater, and those are not to be here.
    /// Letter case is ignored, since one maker writes its helpers' identifiers in another than its app's.
    @Test func `a helper's identifier goes on from its browser's own, but for one that was looked at`() throws {
        var others: [String] = []
        for entry in try Self.shipped().entries {
            let identifiers = entry.programs.map { $0.signingIdentifier.untrusted.lowercased() }
            let own = try #require(identifiers.first)
            others += identifiers.dropFirst().filter { !$0.hasPrefix(own + ".") && !$0.hasPrefix(own + "-") }
        }
        // Firefox's processes for the pages themselves.
        #expect(others == ["org.mozilla.plugincontainer"])
    }

    /// A browser's helpers connect for it. With the app alone on the list, where it connects would be stored.
    @Test func `every browser that is not macOS's is listed with its helpers`() throws {
        for entry in try Self.shipped().entries where entry.programs.first?.team != nil {
            #expect(entry.programs.count > 1, "\(entry.name.untrusted)")
        }
    }
}
