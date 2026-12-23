// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A status's word is never cut (views.md §15.3). "Held, answer not known" is wider than its column, and cut at its end
/// it read "Held, answer not…", which says that there was an answer. Each word is drawn in a row of each height, at the
/// first window and at the smallest.
@MainActor
struct NetworkStatusWordTests {
    /// Every status, with its longest word (`VerdictWord`).
    static let words: [(status: NetworkStatus, text: String)] = NetworkStatus.allCases.map {
        ($0, NetworkFitTests.word(of: $0))
    } + [(.held, "Held, answer not known")]

    private static func ledger(
        _ form: NetworkRow.Form,
        _ status: NetworkStatus,
        _ text: String
    ) -> NetworkLedger {
        NetworkLedger(rows: [NetworkSamples.Sample(
            id: "status", group: form == .service ? NetworkSamples.messaging : NetworkSamples.unrecognized,
            title: form == .service ? "Gmail" : "a.example", detail: form == .service ? "Google LLC" : nil,
            users: NetworkSamples.users([.agent], "Zed"), data: NetworkSamples.size("14 MB"), form: form,
            titleContent: form == .service ? .words : .host, status: status, statusText: text
        ).row])
    }

    @Test(arguments: [NetworkRow.Form.service, .place])
    func `a status is whole in a row of either height, and moves nothing else in it`(form: NetworkRow.Form) throws {
        for (size, _) in NetworkTextCheck.sizes {
            let base = WindowCheck.rects(of: NetworkPreviewContent.content(
                NetworkSamples.card(Self.ledger(form, .inScope, "In scope")), size: size
            ))
            for (status, text) in Self.words {
                let view = NetworkPreviewContent.content(
                    NetworkSamples.card(Self.ledger(form, status, text)), size: size
                )
                let (rects, pixels) = try (WindowCheck.rects(of: view), WindowCheck.pixels(of: view, scheme: .light))
                expectRect(rects, "row.0", height: form == .service ? 36 : 44)
                let own = ["row.0.status", "row.0.word", "row.0.glyph"]
                for (name, rect) in base where !own.contains(name) {
                    #expect(rects[name] == rect, "\(text) moves \(name)")
                }

                let (row, word) = try (#require(rects["row.0"]), #require(rects["row.0.word"]))
                #expect(abs(word.height - (text == "Held, answer not known" ? 28 : 14)) <= 0.5, "\(text): \(word)")
                #expect(word.minY >= row.minY + 4 - 0.5 && word.maxY <= row.maxY - 4 + 0.5, "\(text): \(word)")
                #expect(abs(word.midY - row.midY) <= 0.5, "\(text) is in the middle of its row")
                let ends = try #require(NetworkTextCheck.ends(
                    pixels, band: NetworkTextCheck.bands(of: word, lineHeight: 14).last,
                    background: rgba(.surface1, .light)
                ))
                #expect(ends.end >= 7, "\(text) ends with its own last letter: \(ends.end)")
            }
        }
    }
}
