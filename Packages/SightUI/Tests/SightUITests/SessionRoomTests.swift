// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The widths kept for words of the session's page against the widest words they must hold (views.md §14.8).
@MainActor
struct SessionRoomTests {
    /// The width of a text on one line, at a weight.
    private func width(_ text: String, _ style: TypeStyle, _ weight: TypeStyle.Weight) -> CGFloat {
        let view = Text(verbatim: text).networkType(style, weight: weight).fixedSize().frameProbe("text")
        return WindowCheck.rects(of: view)["text"]?.width ?? .infinity
    }

    @Test func `a time fits the room it is given on the axis`() {
        let formatter = FixedRendering.formatter
        let times = [(0, 50), (10, 50), (12, 40), (22, 0), (22, 40)].map {
            formatter.clockTime(SessionSamples.time($0.0, $0.1))
        }
        let widest = times.map { width($0, .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        #expect(widest <= SessionLayout.tickRoom - 4, "\(widest)")
        // The start's room and half a tick's hold the start's label and half a time's, and 2 points between them.
        #expect(widest + widest / 2 + 2 <= SessionLayout.startRoom + SessionLayout.tickRoom / 2, "\(widest)")
        #expect(width("Yesterday", .micro, TypeStyle.micro.weight) <= SessionLayout.tickRoom - 4)
        let end = times.map { width(SessionText.now($0), .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        #expect(end <= SessionLayout.endRoom + SessionLayout.tickRoom / 2 - widest / 2 - 2, "\(end)")
    }

    /// Other formats write a time wider: "10:50 a. m." in US Spanish. A few are wider than any room that leaves B7's
    /// four times at the smallest window, as Amharic's 61 (§14.8).
    @Test(arguments: ["en_US", "en_GB", "en_IN", "es_US", "es_MX", "de_DE", "fr_FR", "ja_JP", "ko_KR", "zh_TW"])
    func `a time keeps clear of its neighbors and of the end's label in other formats`(locale: String) throws {
        let formatter = try SightFormatter(
            locale: Locale(identifier: locale), calendar: Calendar(identifier: .gregorian),
            timeZone: #require(TimeZone(identifier: "UTC"))
        )
        let times = [(0, 50), (10, 50), (12, 40), (22, 40)].map {
            formatter.clockTime(SessionSamples.time($0.0, $0.1))
        }
        let widest = times.map { width($0, .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        let end = times.map { width(SessionText.now($0), .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        let room = SessionLayout.endRoom + SessionLayout.tickRoom / 2
        #expect(widest <= SessionLayout.tickRoom - 2 && end + widest / 2 + 2 <= room, "\(widest), \(end), \(room)")
    }

    @Test func `a day with its year fits the room it is given, beside another and beside the ends`() {
        let formatter = FixedRendering.formatter
        let days = [(2024, 12, 27), (2024, 11, 30), (2024, 10, 28), (2024, 3, 20)].map { year, month, day in
            let date = DateComponents(calendar: formatter.calendar, year: year, month: month, day: day).date
            return formatter.day(date ?? .distantPast, now: SessionSamples.now)
        }
        #expect(days.first == "Dec 27, 2024")
        let widest = days.map { width($0, .micro, TypeStyle.micro.weight) }.max() ?? .infinity
        #expect(widest <= SessionLayout.yearRoom - 4, "\(widest)")
    }

    @Test func `a mark's word and a read's fit theirs at weight 600`() {
        let mark = SessionLayout.markGlyph + SessionLayout.markGap
        #expect(width("99 stopped", .micro, .semibold) + mark + 4 <= SessionLayout.markRoom)
        let read = SessionLayout.diamond / 2 + SessionLayout.readIndent
        #expect(width("Read your AWS credentials file", .caption, .semibold) + read + 4 <= SessionLayout.readRoom)
    }

    @Test func `every status word fits its column on one line`() {
        for (word, weight) in [
            ("Stopped by you", TypeStyle.Weight.semibold), ("In scope", .regular), ("Seen only", .regular),
        ] {
            #expect(width(word, .caption, weight) <= SessionLayout.statusWidth, "\(word)")
        }
    }

    @Test func `every category of the guide fits its column on one line`() {
        for title in [
            "Model providers", "Package registries", "Your own services", "Content delivery", "Not named yet",
        ] {
            #expect(width(title, .caption, .regular) <= SessionLayout.categoryWidth, "\(title)")
        }
    }
}
