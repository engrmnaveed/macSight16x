// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The help pages against the screens they speak of (M6-04): the meter's figures, the names of sections and rows, and
/// what the window offers on a live day.
struct HelpPagesTests {
    private static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
    )

    /// 1.0, with every part.
    private static let help = HelpPages(
        HelpFacts(
            looks: HelpFacts.Looks(connections: .sampling, processes: .sampling, whileAPageIsOpen: .seconds(1)),
            hasTriedProxiesAndVPNs: true, showsNow: true, hasFirstRun: true,
            updates: HelpFacts.Updates(host: "updates.example"), hasPrivacyAndData: true, canUninstall: true,
            meter: .ofTheMenuBar
        ),
        formatter: formatter
    )

    /// Every text of a page.
    private static func texts(_ page: HelpPage.Subject) throws -> [String] {
        let blocks = try #require(help.page(page)).sections.flatMap(\.blocks)
        return blocks.flatMap { block -> [String] in
            switch block {
            case let .text(words): [words]
            case let .row(name, text): [name, text]
            case .place, .openDownloadPage: []
            }
        }
    }

    // MARK: - The meter

    /// Each figure is where the row's cells change, one step to either side of it.
    @Test func `the figures of the meter are where its cells change`() {
        let meter = HelpFacts.Meter.ofTheMenuBar
        for (cells, share) in [(1, meter.oneCellOfCPU), (2, meter.twoCellsOfCPU), (3, meter.threeCellsOfCPU)] {
            #expect(MeterBoundaries.cpuLevel(share: share) == cells)
            #expect(MeterBoundaries.cpuLevel(share: share + 0.001) == cells + 1)
        }
        #expect(MeterBoundaries.memoryLevel(share: meter.twoCellsOfMemory - 0.001) == 1)
        #expect(MeterBoundaries.memoryLevel(share: meter.twoCellsOfMemory) == 2)
        #expect(MeterBoundaries.networkLevel(rate: meter.noCellOfNetwork, peak: meter.quietNetwork) == 0)
        #expect(MeterBoundaries.networkLevel(rate: meter.noCellOfNetwork + 1, peak: meter.quietNetwork) == 1)
        // A quieter hour is measured against the same rate, and a busier one against its own.
        let halfWay = meter.quietNetwork / 2
        #expect(MeterBoundaries.networkPosition(rate: halfWay, peak: 0)
            == MeterBoundaries.networkPosition(rate: halfWay, peak: meter.quietNetwork))
        #expect(MeterBoundaries.networkPosition(rate: halfWay, peak: 2 * meter.quietNetwork)
            < MeterBoundaries.networkPosition(rate: halfWay, peak: meter.quietNetwork))
    }

    /// "Each cell stands for several times as much as the one before it": three times in a quiet hour, and more in a
    /// busier one. So 4 cells can be far below the busiest moment, and the page doesn't say that they are close to it.
    @Test func `each cell of the network row stands for several times the one before`() throws {
        for peak in [0, 1_000_000, 100_000_000] as [Double] {
            for cells in 1 ... 3 {
                let rate = MeterBoundaries.networkFloor * pow(
                    max(peak, MeterBoundaries.networkPeakFloor) / MeterBoundaries.networkFloor, Double(cells) / 4
                )
                #expect(MeterBoundaries.networkLevel(rate: rate * 1.01, peak: peak) == cells + 1)
                #expect(MeterBoundaries.networkLevel(rate: rate * 1.01 / 3, peak: peak) == cells)
            }
        }
        #expect(try Self.texts(.meter).contains { $0.contains("Each cell stands for several times as much") })
    }

    @Test func `the meter is a square of the cells the page counts`() throws {
        #expect(try Self.texts(.meter).first?.hasPrefix(
            "The meter has \(MeterRow.allCases.count) rows of \(MeterPicture.levels.upperBound) cells."
        ) == true)
    }

    /// The document that lists the pages' words has the figures of the meter that is drawn.
    @Test func `the document has the meter's figures`() throws {
        let document = try String(
            contentsOf: ActivityDemoTests.root.appending(path: "docs/design/help-pages.md"), encoding: .utf8
        )
        for text in try Self.texts(.meter) {
            #expect(document.contains(text), "\(text)")
        }
    }

    // MARK: - Names

    /// The headings of the page about the parts of the app are the names a person sees there.
    @Test func `the sections of the window are named as in its sidebar, in its order`() throws {
        let sections: [MainSection] = [.now, .activity, .agents, .network, .system]
        let headings = try #require(Self.help.page(.shows)).sections.compactMap(\.heading)
        #expect(headings == ["The meter", "Glance", "The window"] + sections.map(\.title))
        // Every section that is offered has its part of the page.
        #expect(Set(MainSection.built).isSubset(of: sections))
    }

    @Test func `a label in quotation marks is one of the app's`() throws {
        let labels = [
            GlanceText.runningNow, DropdownText.couldNotBeRead, DropdownText.notInList, "This Mac only", "Not kept",
            HelpPage.Subject.meter.title, StatusItemText.openApp,
        ]
        let quoted = try Self.texts(.shows).flatMap { text in
            text.matches(of: /“([^”]*)”/).map { String($0.output.1) }
        }
        #expect(Set(quoted) == Set(labels))
    }

    @Test func `the meter's rows are named as in Settings`() throws {
        let blocks = try #require(Self.help.page(.meter)).sections.flatMap(\.blocks)
        let rows = blocks.compactMap { block -> String? in
            guard case let .row(name, _) = block else { return nil }
            return name
        }
        #expect(rows == MeterRow.allCases.map(SettingsText.meterRow))
    }

    /// "Press Command-plus for more detail here […] The other sections have one level of detail."
    @Test func `on a live day only System has more than one level of detail`() throws {
        #expect(try Self.texts(.shows).contains { $0.hasSuffix("The other sections have one level of detail.") })
        for section in [MainSection.now, .activity, .agents, .network] {
            #expect(section.depths(isDemo: false).count == 1, "\(section.title)")
        }
        #expect(MainSection.system.depths(isDemo: false).count > 1)
    }
}
