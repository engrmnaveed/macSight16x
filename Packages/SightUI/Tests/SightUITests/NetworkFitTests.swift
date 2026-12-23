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

    /// The Data today words, of which none is ever cut (the fix round's F1) and one form alone takes two lines: a total
    /// in `body` and "At least …" in `caption`, each alone and with "sent" after it, with every unit of the copy
    /// guide's §7, bytes included ("1 byte", "512 bytes", then KB, MB, GB, and TB, PB and EB past them), and the
    /// words. The widest on one line is "At least 999 MB sent", 110. What was sent of less than 1 KB, "At least 999
    /// bytes sent", is 121.5 and wraps (`NetworkAmountWrapTests`).
    @Test func `the data words fit their column on one line, every unit, but for bytes sent`() {
        let small = ["1 byte", "512 bytes", "999 bytes"]
        let units = ["9.9 KB", "999 KB", "9.9 MB", "999 MB", "9.9 GB", "999 GB", "9.9 TB", "999 TB", "9.9 PB"]
            + ["999 PB", "9.9 EB", "999 EB"]
        var words: [(NetworkAmount.Kind, String)] = (small + units).flatMap {
            [(.exact, $0), (.exact, "\($0) sent"), (.atLeast, "At least \($0)")]
        }
        words += units.map { (.atLeast, "At least \($0) sent") }
        words += [(.notKnown, "Not known"), (.nothingSent, "Nothing sent"), (.nothingSent, "Nothing sent yet")]
        var widest: CGFloat = 0
        for (kind, text) in words {
            let width = Self.width(of: NetworkAmountCell(amount: .init(kind: kind, text: text), place: 0))
            #expect(width <= NetworkLayout.dataColumn, "\(text) is \(width) wide")
            widest = max(widest, width)
        }
        #expect(abs(widest - 110) <= 0.5, "the column is no wider than it needs: \(widest)")
        let bytes = NetworkAmount(kind: .atLeast, text: "At least 999 bytes sent")
        #expect(abs(Self.width(of: NetworkAmountCell(amount: bytes, place: 0)) - 121.5) <= 0.5)
    }

    /// The widest status on one line: a glyph, 6, and the word at weight 600. "Stopped by you" is 104. The one that is
    /// longer, "Held, answer not known", wraps (`NetworkStatusWordTests`).
    @Test func `the widest status fits its column`() {
        for status in NetworkStatus.allCases {
            let word = Self.word(of: status)
            let width = Self.width(of: NetworkStatusCell(status: status, text: word, place: 0))
            #expect(width <= NetworkLayout.statusColumn, "\(word) is \(width) wide")
        }
        let widest = Self.width(of: NetworkStatusCell(status: .stoppedByYou, text: "Stopped by you", place: 0))
        #expect(abs(widest - 104) <= 0.5, "the column is no wider than it needs: \(widest)")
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
