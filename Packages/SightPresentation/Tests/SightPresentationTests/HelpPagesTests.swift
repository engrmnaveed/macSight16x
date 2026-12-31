// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The help pages against the screens they speak of (M6-04): the meter's figures, the names of sections and rows, and
/// what the window offers on a live day.
@Suite(.hangCeiling)
struct HelpPagesTests {
    private static let formatter = SightFormatter(
        locale: Locale(identifier: "en_US"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
    )

    /// 1.0, with every part.
    static let help = HelpPages(
        HelpFacts(
            looks: HelpFacts.Looks(connections: .sampling, processes: .sampling, whileAPageIsOpen: .seconds(1)),
            hasTriedProxiesAndVPNs: true, showsNow: true, hasFirstRun: true,
            updates: HelpFacts.Updates(host: "updates.example", mustMove: false),
            hasPrivacyAndData: true, canUninstall: true,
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
        // Above a trickle that row is full in a quiet hour, so the page doesn't say that a full row means much.
        #expect(MeterBoundaries.networkLevel(rate: meter.allCellsOfQuietNetwork * 0.999, peak: 0) == 3)
        #expect(MeterBoundaries.networkLevel(rate: meter.allCellsOfQuietNetwork * 1.001, peak: 0) == 4)
        #expect(meter.allCellsOfQuietNetwork < meter.quietNetwork / 3)
    }

    /// "At or near zero, or has no reading": the network's row is dark for a trickle, and memory's only for no reading.
    @Test func `a row with no cells is at or near zero`() throws {
        #expect(MeterBoundaries.networkLevel(rate: HelpFacts.Meter.ofTheMenuBar.noCellOfNetwork, peak: 0) == 0)
        #expect(MeterBoundaries.cpuLevel(share: 0) == 0)
        #expect(MeterBoundaries.memoryLevel(share: 0) == 1)
        #expect(try Self.texts(.meter).contains {
            $0.hasPrefix("A row with no cells lit is at or near zero, or has no reading.")
        })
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

    /// Each name in quotation marks is the constant that the app draws there, in the part of the page about that place.
    @Test func `a label in quotation marks is the one drawn in that part of the app`() throws {
        let drawn: [String: Set<String>] = [
            "The meter": [HelpPage.Subject.meter.title],
            "Glance": [VitalsText.diskFree, DropdownText.notInList, GlanceText.runningNow],
            "The window": [GlanceText.openApp],
            MainSection.network.title: [ExposureKey.thisMacOnlyRow.text(), RowKey.notKept.text()],
            MainSection.system.title: [DropdownText.couldNotBeRead],
        ]
        var quoted: [String: Set<String>] = [:]
        for section in try #require(Self.help.page(.shows)).sections {
            for case let .text(words) in section.blocks {
                for label in words.matches(of: /“([^”]*)”/) {
                    quoted[section.heading ?? "", default: []].insert(String(label.output.1))
                }
            }
        }
        #expect(quoted == drawn)
    }

    /// The tiles and the lists under them, by the names on them. The network's tile has no list of apps.
    @Test func `the tiles are named as in Glance`() throws {
        let texts = try Self.texts(.shows)
        let first = [VitalsText.cpu, VitalsText.memory, VitalsText.network].joined(separator: ", ")
        #expect(texts.contains { $0.hasPrefix("At the top are tiles for \(first) and \(VitalsText.battery). ") })
        let withLists = [VitalsText.cpu, VitalsText.memory, DiskDropdownText.disk].joined(separator: ", ")
        #expect(texts.contains { $0.contains(" \(withLists) and \(VitalsText.battery) also list the apps ") })
        #expect(texts.contains { $0.hasPrefix("\(VitalsText.network) shows the traffic of the whole Mac") })
    }

    /// Where a page sends a person to Settings, it is to a tab of that name. The two that are not built yet are the
    /// names that the pages have waiting for them.
    @Test func `the tabs of Settings are named as there`() {
        let texts = Self.help.pages.flatMap(\.sections).flatMap(\.blocks).compactMap { block -> String? in
            guard case let .text(words) = block else { return nil }
            return words
        }
        let named = texts.filter { $0.contains("Settings, under ") }.flatMap { text in
            text.matches(of: /Settings, under ([A-Z][a-z]+(?: [a-z]+)*)/).map { String($0.output.1) }
        }
        let tabs = Set(SettingsTab.allCases.map(\.title))
        #expect(tabs.isSubset(of: named), "\(named)")
        #expect(Set(named).subtracting(tabs).isSubset(of: ["Privacy and data", "Advanced"]), "\(named)")
    }

    // MARK: - Glance's list of CPU

    /// “Not in this list” is what no process Sight measured accounts for. An app that was measured and has no room in
    /// the list is not part of it, so the page doesn't say that it is what the apps in the list leave.
    @MainActor
    @Test func `an app the list has no room for is not in “Not in this list”`() throws {
        let apps = (1 ... 7).map { number in
            [SystemSnapshots.process(Int32(number), "App \(number)", app: nil, cpu: .known(0.2))]
        }
        let some = try #require(DropdownProcessListTests.list(.cpu, DropdownProcessListTests.pass([apps[0]])))
        let many = try #require(DropdownProcessListTests.list(.cpu, DropdownProcessListTests.pass(apps)))
        #expect(many.rows.count == ProcessList.maximumRows && many.rows.count < apps.count)
        #expect(many.notInList != nil && many.notInList == some.notInList)
        // Only the CPU's list has the row.
        #expect(DropdownProcessListTests.list(.memory, DropdownProcessListTests.pass(apps))?.notInList == nil)

        let text = try #require(try Self.texts(.shows).first { $0.contains("“\(DropdownText.notInList)”") })
        #expect(text.hasPrefix("In the \(VitalsText.cpu) list, "))
        #expect(text.contains("that Sight can't put down to any process."))
        // The row's own help tag.
        #expect(text.hasSuffix(DropdownText.notInListHelp))
    }

    @Test func `the meter's rows are named as in Settings`() throws {
        let blocks = try #require(Self.help.page(.meter)).sections.flatMap(\.blocks)
        let rows = blocks.compactMap { block -> String? in
            guard case let .row(name, _) = block else { return nil }
            return name
        }
        #expect(rows == MeterRow.allCases.map(SettingsText.meterRow))
    }

    /// "Press Command-plus for more detail here […] The other sections have one level of detail." `HelpKeysTests`, with
    /// the app's own code, has the two keys.
    @Test func `on a live day only System has more than one level of detail`() throws {
        #expect(try Self.texts(.shows).contains { $0.hasSuffix("The other sections have one level of detail.") })
        for section in [MainSection.now, .activity, .agents, .network] {
            #expect(section.depths(on: .ofLooks).count == 1, "\(section.title)")
        }
        #expect(MainSection.system.depths(on: .ofLooks).count > 1)
    }
}
