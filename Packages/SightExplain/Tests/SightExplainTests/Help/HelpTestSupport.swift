// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What a copy of Sight can have and lack, for the tests of the help pages.
enum HelpPart: String, Sendable, CaseIterable {
    /// Connections and agents on a live day (M6-14).
    case looks
    /// The section Now in the window (M2-14).
    case now
    /// The first run's window (M1-16).
    case firstRun = "first run"
    /// An address to ask for updates (M6-02).
    case updates
    /// The copy runs where an update can replace it.
    case inPlace = "in place"
    /// A trial, on a Mac, of what a look shows of a proxy and of a VPN (sampling.md §8).
    case proxiesAndVPNs = "proxies and VPNs"
    /// Settings, Privacy and data (M6-16).
    case privacyAndData = "privacy and data"
    /// The uninstall (M6-03).
    case uninstall

    /// Every way to have some of them.
    static let everyMix: [Set<HelpPart>] = (0 ..< 1 << allCases.count).map { mix in
        Set(allCases.enumerated().filter { mix & 1 << $0.offset != 0 }.map(\.element))
    }
}

extension HelpFacts {
    /// A host that no copy asks.
    static let madeUpHost = "updates.example"

    /// The sampling provider's own tables, and the time between two looks while a page is open.
    static let sampled = Looks(connections: .sampling, processes: .sampling, whileAPageIsOpen: .seconds(1))

    /// Figures of a made-up meter, none of them the real one's, so that a number written into a sentence shows.
    static let madeUpMeter = Meter(
        oneCellOfCPU: 0.11, twoCellsOfCPU: 0.22, threeCellsOfCPU: 0.33, twoCellsOfMemory: 0.44,
        noCellOfNetwork: 5000, quietNetwork: 660_000, allCellsOfQuietNetwork: 77000
    )

    /// A copy that has these parts and no other.
    init(_ parts: Set<HelpPart>, meter: Meter = madeUpMeter) {
        self.init(
            looks: parts.contains(.looks) ? Self.sampled : nil,
            hasTriedProxiesAndVPNs: parts.contains(.proxiesAndVPNs),
            showsNow: parts.contains(.now),
            hasFirstRun: parts.contains(.firstRun),
            updates: parts.contains(.updates) ? Updates(
                host: Self.madeUpHost, mustMove: !parts.contains(.inPlace)
            ) : nil,
            hasPrivacyAndData: parts.contains(.privacyAndData),
            canUninstall: parts.contains(.uninstall),
            meter: meter
        )
    }
}

extension HelpPages {
    /// The pages of a copy with these parts.
    init(_ parts: Set<HelpPart>) {
        self.init(HelpFacts(parts), formatter: Formats.formatter)
    }

    /// 1.0, with every part.
    static let whole = HelpPages(Set(HelpPart.allCases))

    /// Every text of the pages, titles and headings included, whatever a person reads or hears.
    var everyText: [String] {
        [Self.listName] + introduction + [credit] + pages.flatMap { page in
            [page.title, page.summary] + page.sections.flatMap { section in
                [section.heading].compactMap(\.self) + section.blocks.flatMap(\.texts)
            }
        }
    }

    /// The text of a page's section, its blocks a line each, or `nil` where there is no such section.
    func text(_ subject: HelpPage.Subject, _ heading: String?) -> String? {
        page(subject)?.sections.first { $0.heading == heading }?.blocks.flatMap(\.texts).joined(separator: "\n")
    }
}

extension HelpBlock {
    /// What a person reads of it.
    var texts: [String] {
        switch self {
        case let .text(words): [words]
        case let .row(name, text): [name, text]
        case let .place(path): [path]
        case .openDownloadPage: [UpdateAction.openDownloadPage.title]
        }
    }

    /// The path, where it is one.
    var path: String? {
        guard case let .place(path) = self else { return nil }
        return path
    }
}
