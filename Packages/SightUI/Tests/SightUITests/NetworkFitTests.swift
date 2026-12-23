// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The widest words each column can be given against the column (views.md §5.1, §15.2): a number or a word that its
/// column cuts is what a person would miss, so each is measured at its type and held to B9's width. Where B9's width is
/// not enough, the column is as wide as the frame has it and the words wrap, or the departure is listed.
@MainActor
struct NetworkFitTests {
    static func width(of view: some View, probe: String = "cell") -> CGFloat {
        WindowCheck.rects(of: view.fixedSize().frameProbe(probe))[probe]?.width ?? .infinity
    }

    /// The widest Data today words, which an amount is never cut for (the fix round's F1): a total in `body` and
    /// "At least …" in `caption`, with every unit the copy guide's §7 gives, bytes included ("1 byte", "512 bytes",
    /// then KB, MB, GB, and TB, PB and EB past them), and the words. "At least 999 bytes" is the widest, 96.
    @Test func `the widest data words fit their column, every unit`() {
        let units = ["1 byte", "512 bytes", "999 bytes", "9.9 KB", "999 KB", "9.9 MB", "999 MB", "9.9 GB", "999 GB"]
            + ["9.9 TB", "999 TB", "9.9 PB", "999 PB", "9.9 EB", "999 EB"]
        var words: [(NetworkAmount.Kind, String)] = units.flatMap { [(.exact, $0), (.atLeast, "At least \($0)")] }
        words += [(.notKnown, "Not known"), (.nothingSent, "Nothing sent")]
        for (kind, text) in words {
            let width = Self.width(of: NetworkAmountCell(amount: .init(kind: kind, text: text), place: 0))
            #expect(width <= NetworkLayout.dataColumn, "\(text) is \(width) wide")
        }
        let longest = NetworkAmount(kind: .atLeast, text: "At least 999 bytes")
        let widest = Self.width(of: NetworkAmountCell(amount: longest, place: 0))
        #expect(widest > NetworkLayout.dataColumn - 8, "the column is no wider than it needs: \(widest)")
        #expect(abs(widest - 96) <= 0.5, "the widest form is 96: \(widest)")
    }

    /// The widest status: a glyph, 6, and the word at weight 600. "Stopped by you" is the longest the policy gives.
    @Test func `the widest status fits its column`() {
        for status in NetworkStatus.allCases {
            let word = Self.word(of: status)
            let width = Self.width(of: NetworkStatusCell(status: status, text: word, place: 0))
            #expect(width <= NetworkLayout.statusColumn, "\(word) is \(width) wide")
        }
        let widest = Self.width(of: NetworkStatusCell(status: .stoppedByYou, text: "Stopped by you", place: 0))
        #expect(widest > NetworkLayout.statusColumn - 40, "the column is wider than the longest status needs")
    }

    /// The words of each status, as `SightExplain`'s verdict word gives them (copy guide §5).
    static func word(of status: NetworkStatus) -> String {
        switch status {
        case .inScope: "In scope"
        case .allowed: "Allowed"
        case .new: "New"
        case .noted: "Noted"
        case .held: "Held"
        case .stopped: "Stopped"
        case .stoppedByYou: "Stopped by you"
        case .seenOnly: "Seen only"
        }
    }

    /// The widest category: its name at weight 600 beside the 16 pt symbol and the 8 between. The nine of the copy
    /// guide's list, "Other services", "This Mac", "Browsers", "Not kept" and "Unrecognized".
    @Test func `the widest category fits its column`() {
        let names = [
            "Model providers", "Code hosting", "Package registries", "Documentation", "Your own services",
            "Messaging", "Analytics", "Content delivery", "Other services", "This Mac", "Browsers", "Not kept",
            "Unrecognized",
        ]
        for name in names {
            let group = NetworkGroup(kind: .packageRegistries, title: name)
            let width = Self.width(of: NetworkCategoryCell(group: group, place: 0))
            #expect(width <= NetworkLayout.categoryColumn, "\(name) is \(width) wide")
        }
        let longest = NetworkGroup(kind: .packageRegistries, title: names[2])
        let widest = Self.width(of: NetworkCategoryCell(group: longest, place: 0))
        #expect(widest > NetworkLayout.categoryColumn - 40, "the column is wider than the longest name needs")
    }

    /// First seen: the widest time in US English, "New today, 12:59 PM" (111), fits the column on one line, where B9's
    /// 104 held only its 24-hour "New today, 09:26"; a longer one wraps at its comma, each line inside the column and
    /// the time keeping its day period on its line (the formatter's narrow no-break space), never cut.
    @Test func `first seen fits the widest time, and wraps at its comma rather than cut a time`() {
        let widest = "New today, 12:59\u{202F}PM"
        let one = Self.width(of: NetworkFirstSeenCell(words: widest, place: 0))
        #expect(one <= NetworkLayout.firstSeenColumn, "\(widest) is \(one) wide")
        #expect(one > NetworkLayout.firstSeenColumn - 8, "the column is no wider than it needs: \(one)")
        let oneLine = WindowCheck.rects(of: NetworkFirstSeenCell(words: widest, place: 0).frame(width: 112))
        expectRect(oneLine, "row.0.firstSeen", height: 14)
        let longer = "New today, 12:59:59\u{202F}PM"
        for line in ["New today,", "12:59:59\u{202F}PM", "Seen before", "Not known", "Not kept"] {
            let width = Self.width(of: NetworkFirstSeenCell(words: line, place: 0))
            #expect(width <= NetworkLayout.firstSeenColumn, "\(line) is \(width) wide")
        }
        let cell = NetworkFirstSeenCell(words: longer, place: 0).frame(width: NetworkLayout.firstSeenColumn)
        expectRect(WindowCheck.rects(of: cell), "row.0.firstSeen", height: 28)
        // The row holds them: two lines of `caption` are less than `size-row`.
        #expect(SightSize.sizeRow > 28)
    }

    /// The count beside two marks: "+99" and "99+" fit the 24 the column has left after them (76 − 2 × 20 − 2 × 6).
    @Test func `the count of more users fits beside two marks`() {
        for count in [2, 9, 99] {
            for words in [NetworkText.moreUsers("\(count)"), NetworkText.atLeastMoreUsers("\(count)")] {
                let width = Self.width(of: Text(verbatim: words).sightType(.caption))
                #expect(width <= 24, "\(words) is \(width) wide")
            }
        }
    }
}
