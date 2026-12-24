// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The session page's fills sampled against the color tokens, in light and dark (views.md §5.1, §14.8): what is calm is
/// `ink-3`, only a mark or a notable row takes a status color and only an agent's tile and chip the accent; and what
/// Increase Contrast changes that is not a token's own (X3): the lines' height, the dashed rule, the outlines and the
/// weights.
@MainActor
struct SessionFillTests {
    nonisolated static let schemes: [ColorScheme] = [.light, .dark]

    /// A page drawn, and where its parts are.
    struct Drawn {
        let pixels: Pixels
        let rects: [String: CGRect]

        func part(_ name: String) throws -> CGRect {
            try #require(rects[name], "\(name) was not drawn")
        }

        /// How many pixels of a part are a color, within 3 of 255 on every channel.
        func count(_ name: String, of color: [Int]) throws -> Int {
            let rect = try part(name)
            var count = 0
            for row in max(0, Int(rect.minY * 2)) ..< min(pixels.height, Int(rect.maxY * 2)) {
                for column in max(0, Int(rect.minX * 2)) ..< min(pixels.width, Int(rect.maxX * 2)) {
                    let start = (row * pixels.width + column) * 4
                    let isColor = (0 ..< 3).allSatisfy { abs(Int(pixels.bytes[start + $0]) - color[$0]) <= 3 }
                    count += isColor ? 1 : 0
                }
            }
            return count
        }
    }

    private func draw(
        _ page: AgentSessionPage = SessionSamples.pageWatched,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> Drawn {
        let view = SessionPreviewContent.content(page)
        return try Drawn(
            pixels: WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            rects: WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    // MARK: The lanes

    @Test(arguments: schemes)
    func `the bars are ink-3 on a line baseline, as high as their amounts, with surface-1 above`(
        scheme: ColorScheme
    ) throws {
        let drawn = try draw(scheme: scheme)
        let lane = try drawn.part("network.bars")
        // npm's 38 MB at 9:14, 34 high; the slice at 9:31, 8.2 MB, is 7.3.
        let tallest = lane.minX + 680 * 2.4 / 50
        let floor = lane.maxY - 1
        expectFill(drawn.pixels, at: CGPoint(x: tallest, y: floor - 33.5), rgba(.ink3, scheme), "the tallest bar's top")
        expectFill(drawn.pixels, at: CGPoint(x: tallest, y: floor - 34.5), rgba(.surface1, scheme), "above it")
        let other = lane.minX + 680 * 19.4 / 50
        expectFill(drawn.pixels, at: CGPoint(x: other, y: floor - 7), rgba(.ink3, scheme), "8.2 MB's top")
        expectFill(drawn.pixels, at: CGPoint(x: other, y: floor - 8), rgba(.surface1, scheme), "above it")
        // 9:41, when nothing moved: the baseline alone.
        let quiet = lane.minX + 680 * 29.5 / 50
        expectFill(drawn.pixels, at: CGPoint(x: quiet, y: floor - 1), rgba(.surface1, scheme), "no bar")
        expectFill(drawn.pixels, at: CGPoint(x: quiet, y: floor), over(.line, .surface1, scheme), "the baseline")
    }

    /// An empty lane says that nothing happened. The page of connections read only through 9:59 has nothing to say of
    /// the last three minutes, so its lane has no line there either.
    @Test(arguments: schemes)
    func `the line the bars stand on is broken where the time was not read`(scheme: ColorScheme) throws {
        let drawn = try draw(SessionSamples.behind, scheme: scheme)
        let lane = try drawn.part("network.bars")
        let floor = lane.maxY - 1
        for (minute, isKnown) in [(29.5, true), (46.5, true), (47.5, false), (48.5, false), (49.5, false)] {
            let color = isKnown ? over(.line, .surface1, scheme) : rgba(.surface1, scheme)
            let point = CGPoint(x: lane.minX + 680 * minute / 50, y: floor)
            expectFill(drawn.pixels, at: point, color, "minute \(minute)")
        }
    }

    @Test(arguments: schemes)
    func `the slice of a new contact is a bar like any other, in ink-3`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        for token in [ColorToken.notice, .warn, .danger, .accent] {
            #expect(try drawn.count("network.bars", of: rgba(token, scheme)) == 0, "\(token)")
            #expect(try drawn.count("commands.lane", of: rgba(token, scheme)) == 0, "\(token)")
        }
    }

    /// B7: `top: 2px; bottom: 2px`. X3: `top: 0; bottom: 0`.
    @Test(arguments: schemes, [false, true])
    func `the command lines are ink-3, and reach the lane's edges with Increase Contrast`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let drawn = try draw(scheme: scheme, contrast: contrast)
        let lane = try drawn.part("commands.lane")
        let line = CGPoint(x: lane.minX, y: lane.midY)
        expectFill(drawn.pixels, at: line, rgba(.ink3, scheme), "the first line")
        expectFill(
            drawn.pixels, at: CGPoint(x: lane.minX + 1.5, y: lane.midY), rgba(.surface1, scheme), "between two lines"
        )
        let edge = rgba(contrast ? .ink3 : .surface1, scheme)
        expectFill(drawn.pixels, at: CGPoint(x: lane.minX, y: lane.minY + 1), edge, "the lane's top edge")
        expectFill(drawn.pixels, at: CGPoint(x: lane.minX, y: lane.maxY - 1), edge, "the lane's bottom edge")
    }

    // MARK: Marks

    @Test(arguments: schemes)
    func `a mark's glyph and word are in its status color, and a read's diamond in ink`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        for (place, token) in [ColorToken.notice, .danger].enumerated() {
            #expect(try drawn.count("mark.\(place).glyph", of: rgba(token, scheme)) > 0)
            #expect(try drawn.count("mark.\(place).word", of: rgba(token, scheme)) > 0)
        }
        let diamond = try drawn.part("read.0.diamond")
        expectFill(
            drawn.pixels, at: CGPoint(x: diamond.midX, y: diamond.midY), rgba(.ink, scheme), "the diamond"
        )
        // It is turned: the corner of the square it is made from is bare.
        expectFill(
            drawn.pixels, at: CGPoint(x: diamond.minX + 0.5, y: diamond.minY + 0.5), rgba(.surface1, scheme),
            "the corner"
        )
    }

    // MARK: The files line

    @Test(arguments: schemes, [false, true])
    func `the rule over the files line is dashed line-strong, twice as thick with Increase Contrast`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let drawn = try draw(SessionSamples.page, scheme: scheme, contrast: contrast)
        let rule = try drawn.part("files.border")
        let dash = over(.lineStrong, .surface1, scheme)
        let row = Int(rule.maxY * 2) - 1
        let inked = (Int(rule.minX * 2) ..< Int(rule.maxX * 2)).count { column in
            zip((drawn.pixels[column, row] ?? []).prefix(3), dash).allSatisfy { abs($0 - $1) <= 3 }
        }
        // Three on, two off.
        let share = Double(inked) / Double(rule.width * 2)
        #expect(abs(share - 0.6) < 0.05, "\(share)")
        #expect(rule.height == (contrast ? 2 : 1))
    }

    // MARK: The ledger

    /// The room beside the ledger waits for the scope's, the reach's and the resources' cards: it is bare.
    @Test(arguments: schemes)
    func `nothing is drawn beside the ledger`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        let ledger = try drawn.part("ledger")
        let content = try drawn.part("content")
        let bare = rgba(.surface0, scheme)
        #expect(abs(content.maxX - ledger.maxX - 364) <= 0.5, "316, 24 before it and the inset of 24 after it")
        for row in Int(ledger.minY * 2) ..< Int(ledger.maxY * 2) {
            for column in Int(ledger.maxX * 2) + 1 ..< Int(content.maxX * 2) {
                let start = (row * drawn.pixels.width + column) * 4
                let isBare = (0 ..< 3).allSatisfy { abs(Int(drawn.pixels.bytes[start + $0]) - bare[$0]) <= 2 }
                guard isBare else {
                    Issue.record("something is drawn at \(column / 2), \(row / 2)")
                    return
                }
            }
        }
    }

    @Test(arguments: schemes)
    func `what goes with a name is in ink-3 after it, and a name alone has none`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        #expect(try drawn.count("row.6.name", of: rgba(.ink, scheme)) > 0)
        let secondary = try drawn.count("row.6.name", of: rgba(.ink3, scheme))
        let alone = try drawn.count("row.0.name", of: rgba(.ink3, scheme))
        #expect(secondary > 4 * max(alone, 1), "\(secondary) beside \(alone) at the edges of a name's letters")
    }

    /// Only what is new, held or stopped takes a color: a row in scope has none, nor does the page around it.
    @Test(arguments: schemes)
    func `only a notable row takes a status color, and never the accent`(scheme: ColorScheme) throws {
        let drawn = try draw(scheme: scheme)
        let tokens = [ColorToken.notice, .warn, .danger, .accent, .ok]
        for place in 0 ..< 8 {
            let expected: ColorToken? = [5: .notice, 7: .danger][place]
            for token in tokens {
                let count = try drawn.count("row.\(place)", of: rgba(token, scheme))
                #expect((count > 0) == (token == expected), "row \(place), \(token): \(count)")
            }
            #expect(try drawn.count("row.\(place).name", of: rgba(.ink, scheme)) > 0, "a name is in ink")
        }
    }

    @Test(arguments: schemes, [false, true])
    func `the chip is accent-soft, with an outline only with Increase Contrast`(
        scheme: ColorScheme,
        contrast: Bool
    ) throws {
        let drawn = try draw(scheme: scheme, contrast: contrast)
        let chip = try drawn.part("header.chip")
        let fill = over(.accentSoft, .surface0, scheme)
        expectFill(drawn.pixels, at: CGPoint(x: chip.minX + 4, y: chip.midY), fill, "the chip")
        let edge = drawn.pixels[Int(chip.minX * 2), Int(chip.midY * 2)] ?? []
        let isFill = zip(edge, fill).allSatisfy { abs($0 - $1) <= 2 }
        #expect(isFill != contrast, "the chip's edge is \(edge)")
        #expect(try drawn.count("header.chip", of: rgba(.accent, scheme)) > 0, "the spark is in accent")
    }

    // MARK: Weights (X3)

    /// The ink a part leaves in a light render: heavier text leaves more.
    private func ink(_ name: String, contrast: Bool) throws -> Int {
        let drawn = try draw(scheme: .light, contrast: contrast)
        let rect = try drawn.part(name)
        let background = rgba(.surface1, .light)
        return (Int(rect.minY * 2) ..< Int(rect.maxY * 2)).reduce(0) { total, row in
            total + (Int(rect.minX * 2) ..< Int(rect.maxX * 2)).reduce(0) { sum, column in
                sum + zip(drawn.pixels[column, row] ?? background, background).map { abs($0 - $1) }.reduce(0, +)
            }
        }
    }

    @Test(arguments: ["mark.0.word", "mark.1.word", "read.0.words"])
    func `a mark's word and a read's are heavier with Increase Contrast`(name: String) throws {
        let (calm, strong) = try (ink(name, contrast: false), ink(name, contrast: true))
        #expect(Double(strong) > Double(calm) * 1.02, "\(name): \(calm), then \(strong)")
    }

    @Test func `a status word is at weight 600 where it is notable, whatever the contrast`() throws {
        for name in ["row.5.word", "row.7.word", "row.0.word"] {
            #expect(try ink(name, contrast: false) == ink(name, contrast: true), "\(name)")
        }
    }
}
