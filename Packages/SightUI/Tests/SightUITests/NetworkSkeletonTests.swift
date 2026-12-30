// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// What stands in the card's place before the day is read (views.md §15.5, §15.9): blocks in the columns of the card
/// that comes, or in none where that is not known. F4's own, for a card by place, is held in `NetworkPageTests`.
@MainActor
struct NetworkSkeletonTests {
    private func rects(
        _ page: NetworkPage?,
        loading: NetworkCardKind?,
        size: CGSize = NetworkPreviewContent.first
    ) -> [String: CGRect] {
        WindowCheck.rects(of: NetworkPreviewContent.content(page, loading: loading, size: size))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    /// What only a card by place draws, or its skeleton.
    private static let partsByPlace = ["category", "service", "data", "firstSeen", "status"].map { "header.\($0)" }
        + ["row.0", "skeleton.0.data"]

    /// What only a card by program draws, or its skeleton.
    private static let partsByProgram = ["header.address", "header.lastSeen", "program.0", "skeleton.0.address"]

    /// The blocks stand where the cells will, a title's over its column, and a row is as high as one of one address.
    @Test func `a day by program loads in the columns of its own card`() throws {
        for size in [NetworkPreviewContent.first, NetworkPreviewContent.minimum] {
            let loading = rects(nil, loading: .byProgram, size: size)
            let list = rects(NetworkSamples.sampledDay, loading: .byProgram, size: size)
            let card = try part(loading, "card")
            try expectRect(
                loading, "card", left: part(list, "card").minX, width: part(list, "card").width, height: 28 + 6 * 36
            )
            for (block, title) in [("skeleton.title.0", "header.usedBy"), ("skeleton.title.1", "header.address")] {
                try expectRect(loading, block, left: part(list, title).minX)
            }
            // The fourth program has one address, so its row has no count and is a row of one line.
            let row = try part(list, "program.3")
            for place in 0 ..< 6 {
                let top = card.minY + 28 + CGFloat(place) * 36
                expectRect(loading, "skeleton.\(place)", top: top, height: row.height)
                for (name, cell) in [
                    ("mark", "mark"),
                    ("name", "name"),
                    ("address", "address.0"),
                    ("lastSeen", "lastSeen"),
                ] {
                    let (block, cell) = try (
                        part(loading, "skeleton.\(place).\(name)"), part(list, "program.3.\(cell)")
                    )
                    #expect(abs(block.minX - cell.minX) <= 0.5, "\(name) of \(place)")
                    #expect(abs((block.midY - top) - (cell.midY - row.minY)) <= 2, "\(name) of \(place)")
                }
            }
        }
    }

    /// Wrong titles would shift, so there are none.
    @Test func `where the card is not known the header has no title and the rows no columns`() throws {
        let loading = rects(nil, loading: nil)
        let card = try part(loading, "card")
        expectRect(loading, "header", left: card.minX, top: card.minY, width: card.width, height: 28)
        for place in 0 ..< 6 {
            expectRect(loading, "skeleton.\(place)", top: card.minY + 28 + CGFloat(place) * 36, height: 36)
            expectRect(loading, "skeleton.\(place).block", left: card.minX + 16)
        }
        let columns = ["skeleton.title.0", "skeleton.title.1"] + Self.partsByPlace + Self.partsByProgram
        #expect(columns.allSatisfy { loading[$0] == nil })
        // So the page is the same height whichever card comes.
        for kind in NetworkCardKind.allCases {
            #expect(try part(rects(nil, loading: kind), "card") == card)
        }
    }

    /// No column comes or goes when the day has been read.
    @Test func `a page told of no names draws no column of a card by place, before the day is read and after`() {
        for page in [nil, NetworkSamples.sampledDay] {
            let rects = rects(page, loading: .byProgram)
            #expect(Self.partsByPlace.allSatisfy { rects[$0] == nil })
            #expect(Self.partsByProgram.contains { rects[$0] != nil })
        }
        for page in [nil, NetworkSamples.day] {
            let rects = rects(page, loading: .byPlace)
            #expect(Self.partsByProgram.allSatisfy { rects[$0] == nil })
            #expect(Self.partsByPlace.contains { rects[$0] != nil })
        }
    }
}
