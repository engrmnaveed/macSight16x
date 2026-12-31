// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Which pages a copy of Sight has, and what is on them (M6-04): never one that is empty, and never a sentence about a
/// part that the copy doesn't have.
struct HelpPagesTests {
    @Test func `the whole has seven pages, in their order`() {
        #expect(HelpPages.whole.pages.map(\.title) == [
            "What Sight shows", "Reading the meter", "What Sight can't see", "What a program can still do",
            "What leaves this Mac", "What Sight keeps", "Removing Sight",
        ])
        #expect(HelpPages.title == "16x Sight Help")
        #expect(HelpPages.whole.pages.map(\.id) == HelpPage.Subject.allCases)
    }

    /// Over every way to have some of the parts and lack the others.
    @Test func `no copy has an empty page, an empty section or an empty line`() {
        #expect(Set(HelpPart.everyMix).count == 256)
        for parts in HelpPart.everyMix {
            let help = HelpPages(parts)
            #expect(!help.pages.isEmpty)
            for page in help.pages {
                #expect(!page.sections.isEmpty, "\(page.title)")
                #expect(page.sections.allSatisfy { !$0.blocks.isEmpty }, "\(page.title)")
                #expect(Set(page.sections.map(\.heading)).count == page.sections.count, "\(page.title)")
                #expect(page.sections.dropFirst().allSatisfy { $0.heading != nil }, "\(page.title)")
            }
            #expect(help.everyText.allSatisfy { !$0.isEmpty && $0.first != " " && $0.last != " " })
            #expect(help.pages.map(\.id) == HelpPage.Subject.allCases.filter { help.page($0) != nil })
        }
    }

    /// Nothing leads to a page that is not there, and a heading is not left standing over nothing.
    @Test func `a section with nothing to say is none`() {
        #expect(HelpSection("Agents", []) == nil)
        #expect(HelpSection("Agents", [nil, .text("Not so.", if: false)]) == nil)
        #expect(HelpSection("Agents", [nil, .text("So.", if: true)])?.blocks == [.text("So.")])
    }

    /// A copy with a part has all that a copy without it has, but for what the part's own sentences take the place of.
    @Test func `what a copy without a part says instead`() {
        let whole = Set(HelpPages.whole.everyText)
        let others = Set(HelpPart.everyMix.flatMap { HelpPages($0).everyText }).subtracting(whole)
        #expect(others == [
            // Built from source.
            "This copy was built from source, so it doesn't check for updates.", "Nothing.",
            // A release still on its disk image.
            "Move Sight to Applications first.",
            "Sight's version, to updates.example. The server also sees your internet address, as any server does.",
            // With no connections, the vitals are all that is kept, and no connection is shown.
            "This Mac's vitals, every quarter of an hour.", "This Mac's vitals, hour by hour.",
            "Sight can't stop, hold or pause a connection.",
        ])
    }

    /// The build of a contributor today: vitals, no connections, no address, and none of the parts still to come.
    @Test func `a copy with none of the parts speaks of none`() {
        let help = HelpPages([])
        for text in help.everyText {
            for word in ["was connected", "is connected", "are connected", "update address", "Uninstall", "session"] {
                #expect(!text.contains(word), "“\(word)” in: \(text)")
            }
        }
        #expect(help.page(.shows)?.sections.map(\.heading) == [nil, "The meter", "Glance", "The window", "System"])
        #expect(help.page(.limits)?.sections.map(\.heading) == ["Amounts", "What was said", "Permissions", "Stopping"])
        #expect(help.page(.removing)?.sections.map(\.heading) == ["If you only move the app to the Trash"])
    }

    @Test func `the numbers of the meter are the ones given`() {
        let texts = HelpPages.whole.page(.meter)?.sections.flatMap(\.blocks).flatMap(\.texts) ?? []
        #expect(texts.contains("1 cell up to 11% of the CPU in use, 2 up to 22%, 3 up to 33%, and 4 above that."))
        #expect(texts.contains { $0.hasPrefix("1 cell below 44% of the memory in use, and 2 from there. ") })
        #expect(texts.contains(
            "In a quiet hour the network row is measured against 660 KB/s. At 5.0 KB/s or less it has no cells, and "
                + "above about 77 KB/s it has all 4."
        ))
        // A dark row can be a little above zero, and a full one far from much.
        #expect(texts.contains { $0.hasPrefix("A row with no cells lit is at or near zero, or has no reading. ") })
        #expect(texts.contains("A full row isn't a fault."))
    }

    @Test func `the time between looks is the one given`() throws {
        var connections = ProviderCapabilities.sampling
        connections.interval = .seconds(7)
        let facts = HelpFacts(
            looks: HelpFacts.Looks(connections: connections, processes: .sampling, whileAPageIsOpen: .seconds(1)),
            hasTriedProxiesAndVPNs: false, showsNow: false, hasFirstRun: false, updates: nil,
            hasPrivacyAndData: false, canUninstall: false, meter: HelpFacts.madeUpMeter
        )
        let help = HelpPages(facts, formatter: Formats.formatter)
        let text = try #require(help.text(.limits, "Short connections"))
        #expect(text.contains("Sight looks every 7 seconds, and every second while"))
        #expect(text.contains("At 7 seconds, most connections that last only a second are missed."))
    }

    @Test func `the host is the one given, and stands in one sentence`() {
        let texts = HelpPages.whole.everyText.filter { $0.contains(HelpFacts.madeUpHost) }
        #expect(texts == ["The check goes to updates.example."])
    }

    @Test func `even with a first run a release must be in place before the page describes the switch`() {
        let parts = Set(HelpPart.allCases).subtracting([.inPlace])
        let blocks = HelpPages(parts).page(.leaves)?.sections.flatMap(\.blocks) ?? []
        #expect(blocks.contains(.text(UpdateText.limit(.notInApplications))))
        #expect(!blocks.contains(.text(UpdateText.whatACheckSends)))
        #expect(!blocks.contains(.text(UpdateText.whenTheFirstCheckComes)))
        #expect(!blocks.contains(.text(UpdateText.howToTurnChecksOff)))
    }

    /// Whoever is asked for updates can hold one back, so a copy that asks says how to compare. One built from source
    /// asks nobody, and is not on the download page either.
    @Test func `only a copy with an update address is compared with the download page`() {
        for parts in HelpPart.everyMix {
            let blocks = HelpPages(parts).page(.leaves)?.sections.flatMap(\.blocks) ?? []
            let asks = parts.contains(.updates)
            #expect(blocks.contains(.text(UpdateText.whoCanHoldAVersionBack)) == asks)
            #expect(blocks.contains(.text(UpdateText.howToCompare)) == asks)
            #expect(blocks.contains(.openDownloadPage) == asks)
        }
    }

    /// What a look shows of a proxy and of a VPN is a hypothesis until it is tried (sampling.md §8). That Sight looks
    /// at connections is not enough to say it.
    @Test func `nothing is said of a proxy or a VPN before it was tried`() {
        for parts in HelpPart.everyMix {
            let says = HelpPages(parts).everyText.contains { $0.contains("proxy") || $0.contains("VPN") }
            #expect(says == parts.isSuperset(of: [.looks, .proxiesAndVPNs]))
        }
    }
}
