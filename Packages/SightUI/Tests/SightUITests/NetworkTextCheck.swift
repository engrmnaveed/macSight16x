// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI

/// Measuring and reading the text the ledger draws, for the checks that a cell is cut only where its rules say
/// (views.md §15.3): how tall a text is when nothing cuts it, and where the ink of a drawn line begins and ends.
@MainActor
enum NetworkTextCheck {
    /// The first window's content area and the smallest's, with the Service column each leaves.
    static let sizes: [(size: CGSize, service: CGFloat)] = [
        (NetworkPreviewContent.first, NetworkLayout.columns(width: 924)[1]),
        (NetworkPreviewContent.minimum, NetworkLayout.columns(width: 704)[1]),
    ]

    /// How tall `text` is at `width` in a type when no limit cuts it: every line it needs.
    static func naturalHeight(_ text: String, type: TypeStyle, lineHeight: CGFloat, width: CGFloat) -> CGFloat {
        let view = Text(AttributedString(text))
            .sightType(type, lineHeight: lineHeight)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
            .frameProbe("natural")
        return WindowCheck.rects(of: view)["natural"]?.height ?? 0
    }

    /// A ledger of one place with the title and the second line given.
    static func place(
        title: String,
        _ titleContent: NetworkRow.Content,
        detail: String?,
        _ detailContent: NetworkRow.Content = .words
    ) -> NetworkLedger {
        NetworkLedger(rows: [NetworkSamples.Sample(
            id: "place", group: NetworkSamples.unrecognized, title: title, detail: detail,
            users: NetworkSamples.users([.agent], "Zed"), data: NetworkSamples.notKnown, form: .place,
            titleContent: titleContent, detailContent: detailContent
        ).row])
    }

    /// How many rows of pixels, at 2×, hold ink in a rectangle given in points.
    static func inkRows(_ pixels: Pixels, in rect: CGRect, background: [Int]) -> Int {
        let columns = Int(rect.minX * 2) ..< Int(rect.maxX * 2)
        return (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).count { row in
            columns.contains { column in
                let pixel = pixels[column, row] ?? background
                return zip(pixel.prefix(3), background).contains { abs($0 - $1) > 60 }
            }
        }
    }

    /// The first and last columns, in points, that hold ink in a rectangle, or `nil` where there is none.
    static func inkSpan(_ pixels: Pixels, in rect: CGRect, background: [Int]) -> (first: CGFloat, last: CGFloat)? {
        let inked = (Int(rect.minX * 2) ..< Int(rect.maxX * 2)).filter { column in
            (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).contains { row in
                let pixel = pixels[column, row] ?? background
                return zip(pixel.prefix(3), background).contains { abs($0 - $1) > 60 }
            }
        }
        guard let first = inked.first, let last = inked.last else { return nil }
        return (CGFloat(first) / 2, CGFloat(last + 1) / 2)
    }

    /// The rows of a drawn text as bands of `lineHeight`, the first and the last, from its rectangle.
    static func bands(of rect: CGRect, lineHeight: CGFloat) -> (first: CGRect, last: CGRect) {
        (
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: lineHeight),
            CGRect(x: rect.minX, y: rect.maxY - lineHeight, width: rect.width, height: lineHeight)
        )
    }

    /// How many rows of ink a 4 pt window at the start of a band holds, and one at its end: a letter or a digit
    /// reaches the x-height or more (8 or more rows at 2×); an ellipsis is a few dots on the baseline (4 or fewer).
    static func ends(_ pixels: Pixels, band: CGRect, background: [Int]) -> (start: Int, end: Int)? {
        guard let span = inkSpan(pixels, in: band, background: background) else { return nil }
        let start = CGRect(x: span.first, y: band.minY, width: 4, height: band.height)
        let end = CGRect(x: span.last - 4, y: band.minY, width: 4, height: band.height)
        return (
            inkRows(pixels, in: start, background: background),
            inkRows(pixels, in: end, background: background)
        )
    }
}
