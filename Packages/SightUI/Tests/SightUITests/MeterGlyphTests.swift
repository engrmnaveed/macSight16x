// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import Testing

/// The menu bar meter's pixels (spike S5 §1, §6): every picture drawn at 1× and 2×, standard and Increase Contrast,
/// compared pixel by pixel with a grid built from the rules, not from the drawing code.
struct MeterGlyphTests {
    /// Every picture one, two, three and four rows can make: five levels each, 780 in all.
    static let everyPicture: [MeterPicture] = (1 ... 4).flatMap { count in
        everyLevels.filter { levels in MeterRow.allCases.dropFirst(count).allSatisfy { levels[$0] == 0 } }
            .map { MeterPicture($0, showing: Array(MeterRow.allCases.prefix(count))) }
    }

    /// Every level of every row, 625 in all.
    private static let everyLevels: [MeterLevels] = MeterPicture.levels.flatMap { cpu in
        MeterPicture.levels.flatMap { memory in
            MeterPicture.levels.flatMap { network in
                MeterPicture.levels.map { MeterLevels(cpu: cpu, memory: memory, network: network, agents: $0) }
            }
        }
    }

    /// How far down the first row starts, in points, by how many rows are shown: each row that is off leaves 4 free,
    /// half of them above, so the others stand in the middle.
    static let pointsAbove = [4: 0, 3: 2, 2: 4, 1: 6]

    /// The device pixels each cell column (and each of four rows) covers, counted from the left (and the top), at each
    /// scale.
    ///
    /// The rules, written out: cells of 3 pt with 1 pt gaps, the inset on the pixel grid, 0 at 1× and one pixel at
    /// 2× (S5 §8, ask 1).
    static let cellPixels: [Int: [ClosedRange<Int>]] = [
        1: [0 ... 2, 4 ... 6, 8 ... 10, 12 ... 14],
        2: [1 ... 6, 9 ... 14, 17 ... 22, 25 ... 30],
    ]

    /// A lit cell's alpha.
    static let lit: UInt8 = 255

    /// An unlit cell's alpha: 22 percent of 255, or 40 percent with Increase Contrast (`cell-off`).
    static func unlit(increasedContrast: Bool) -> UInt8 {
        increasedContrast ? 102 : 56
    }

    /// The glyph's parts are written out in `MeterPicture.BarGlyph`; together they must fill the token's square: four
    /// cells, three gaps between them and the inset on both sides.
    @Test func `the cells, gaps and inset add up to size-bar-glyph`() {
        let parts = MeterPicture.BarGlyph.self
        let cells = CGFloat(MeterPicture.size)
        #expect(cells * parts.cell + (cells - 1) * parts.gap + 2 * parts.inset == SightSize.sizeBarGlyph)
    }

    @Test func `there are 780 pictures, all different`() {
        #expect(Self.everyPicture.count == 780)
        #expect(Set(Self.everyPicture).count == 780)
    }

    @Test(arguments: [1, 2], [false, true])
    func `every picture's every pixel is the rules' alpha`(scale: Int, increasedContrast: Bool) throws {
        var mismatches = 0
        for picture in Self.everyPicture {
            let drawn = try Self.alphas(of: picture, scale: scale, increasedContrast: increasedContrast)
            let expected = try Self.expected(picture, scale: scale, increasedContrast: increasedContrast)
            guard drawn != expected else { continue }
            mismatches += 1
            // Name only the first few pictures that differ, so one broken rule does not print 780 failures.
            if mismatches <= 3 {
                Issue.record("""
                \(picture.rows) at \(scale)×, Increase Contrast \(increasedContrast), drew:
                \(Self.art(drawn))
                The rules give:
                \(Self.art(expected))
                """)
            }
        }
        #expect(mismatches == 0, "\(mismatches) of 780 pictures differ from the rules")
    }

    /// At 1× a cell is three pixels; a half-pixel edge would turn each into a grey smear over four (S5 §3.2).
    @Test(arguments: [1, 2], [false, true])
    func `no pixel is partly covered`(scale: Int, increasedContrast: Bool) throws {
        let allowed: Set<UInt8> = [0, Self.unlit(increasedContrast: increasedContrast), Self.lit]
        var seen: Set<UInt8> = []
        for picture in Self.everyPicture {
            try seen.formUnion(Self.alphas(of: picture, scale: scale, increasedContrast: increasedContrast).joined())
        }
        #expect(seen == allowed)
    }

    @Test func `the calm meter of the sample, at 1×`() throws {
        let calm = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0)
        #expect(try Self.art(Self.alphas(of: calm, scale: 1, increasedContrast: false)) == """
        ###.+++.+++.+++.
        ###.+++.+++.+++.
        ###.+++.+++.+++.
        ................
        ###.###.+++.+++.
        ###.###.+++.+++.
        ###.###.+++.+++.
        ................
        ###.###.+++.+++.
        ###.###.+++.+++.
        ###.###.+++.+++.
        ................
        +++.+++.+++.+++.
        +++.+++.+++.+++.
        +++.+++.+++.+++.
        ................
        """)
    }

    /// A1's busy meter: CPU full, memory, network and agents at three.
    @Test func `the busy meter of A1, at 1×`() throws {
        let busy = MeterPicture(cpu: 4, memory: 3, network: 3, agents: 3)
        #expect(try Self.art(Self.alphas(of: busy, scale: 1, increasedContrast: false)) == """
        ###.###.###.###.
        ###.###.###.###.
        ###.###.###.###.
        ................
        ###.###.###.+++.
        ###.###.###.+++.
        ###.###.###.+++.
        ................
        ###.###.###.+++.
        ###.###.###.+++.
        ###.###.###.+++.
        ................
        ###.###.###.+++.
        ###.###.###.+++.
        ###.###.###.+++.
        ................
        """)
    }

    /// E2: a row that is off is gone, and the others keep their size and stand in the middle.
    @Test func `the calm meter with memory off and the network first, at 1×`() throws {
        let calm = MeterLevels(cpu: 1, memory: 2, network: 2, agents: 0)
        let picture = MeterPicture(calm, showing: [.network, .cpu, .agents])
        #expect(try Self.art(Self.alphas(of: picture, scale: 1, increasedContrast: false)) == """
        ................
        ................
        ###.###.+++.+++.
        ###.###.+++.+++.
        ###.###.+++.+++.
        ................
        ###.+++.+++.+++.
        ###.+++.+++.+++.
        ###.+++.+++.+++.
        ................
        +++.+++.+++.+++.
        +++.+++.+++.+++.
        +++.+++.+++.+++.
        ................
        ................
        ................
        """)
    }

    @Test func `the empty and the full meter, at 1×`() throws {
        let empty = try Self.art(Self.alphas(of: MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0), scale: 1))
        let full = try Self.art(Self.alphas(of: MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4), scale: 1))
        let unlitRow = "+++.+++.+++.+++."
        let litRow = "###.###.###.###."
        let gap = "................"
        let rows = { (cells: String) in
            Array(repeating: [cells, cells, cells, gap], count: 4).joined().joined(separator: "\n")
        }
        #expect(empty == rows(unlitRow))
        #expect(full == rows(litRow))
    }

    /// At 2× the inset is one whole pixel, so the glyph has a one-pixel margin on every side.
    @Test func `the calm meter of the sample, at 2×`() throws {
        let calm = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0)
        let art = try Self.art(Self.alphas(of: calm, scale: 2, increasedContrast: false)).split(separator: "\n")
        let margin = String(repeating: ".", count: 32)
        let cpu = ".######..++++++..++++++..++++++."
        let twoLit = ".######..######..++++++..++++++."
        let agents = ".++++++..++++++..++++++..++++++."
        var expected = [margin]
        for (index, row) in [cpu, twoLit, twoLit, agents].enumerated() {
            expected += Array(repeating: row, count: 6)
            expected += index < 3 ? [margin, margin] : [margin]
        }
        #expect(art == expected.map { Substring($0) })
    }

    @Test func `with Increase Contrast only the unlit cells are stronger`() throws {
        let calm = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0)
        let standard = try Self.alphas(of: calm, scale: 2, increasedContrast: false)
        let contrast = try Self.alphas(of: calm, scale: 2, increasedContrast: true)
        let pairs = Set(zip(standard.joined(), contrast.joined()).map { [$0, $1] })
        #expect(pairs == [[0, 0], [56, 102], [255, 255]])
    }

    /// A template image has one opacity per pixel whatever the bar's appearance, so `cell-off` must have one alpha in
    /// both themes, with and without Increase Contrast.
    @Test func `cell-off has one alpha in light and dark`() {
        let token = ColorToken.cellOff
        #expect(token.light.alpha == token.dark.alpha)
        #expect(token.increaseContrastLight.alpha == token.increaseContrastDark.alpha)
        for increasedContrast in [false, true] {
            let alpha = CGFloat(Self.unlit(increasedContrast: increasedContrast)) / 255
            #expect(MeterGlyph.unlitOpacity(increasedContrast: increasedContrast) == alpha)
        }
    }

    /// The caller's fill color is still in force after the glyph is drawn.
    @Test func `drawing leaves the context's state as it was`() throws {
        let context = try #require(Self.context(scale: 1))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        let full = MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4)
        MeterGlyph.draw(full, in: context, scale: 1, increasedContrast: true)
        // The bottom-right pixel is outside every cell at 1×.
        context.fill(CGRect(x: 15, y: 0, width: 1, height: 1))
        let data = try #require(context.data).bindMemory(to: UInt8.self, capacity: 16 * context.bytesPerRow)
        let pixel = 15 * context.bytesPerRow + 15 * 4
        #expect((0 ..< 4).map { data[pixel + $0] } == [255, 0, 0, 255])
    }

    // MARK: - Drawing and the rules' grid

    /// A clear bitmap of the glyph's square at a scale, in device pixels, with its user space in points.
    static func context(scale: Int) -> CGContext? {
        let side = Int(SightSize.sizeBarGlyph) * scale
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: side * 4,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        return context
    }

    /// Each device pixel's alpha after drawing a picture, rows from the top.
    static func alphas(of picture: MeterPicture, scale: Int, increasedContrast: Bool = false) throws -> [[UInt8]] {
        let context = try #require(context(scale: scale))
        MeterGlyph.draw(picture, in: context, scale: CGFloat(scale), increasedContrast: increasedContrast)
        let data = try #require(context.data)
        let side = context.width
        let bytes = data.bindMemory(to: UInt8.self, capacity: side * context.bytesPerRow)
        // A bitmap context's first row in memory is the top of the image.
        return (0 ..< side).map { row in
            (0 ..< side).map { column in bytes[row * context.bytesPerRow + column * 4 + 3] }
        }
    }

    /// The alpha every pixel should have: lit, unlit or clear, from the cells' pixel ranges.
    static func expected(_ picture: MeterPicture, scale: Int, increasedContrast: Bool) throws -> [[UInt8]] {
        let ranges = try #require(cellPixels[scale])
        let above = try #require(pointsAbove[picture.rows.count]) * scale
        let side = Int(SightSize.sizeBarGlyph) * scale
        let unlit = unlit(increasedContrast: increasedContrast)
        return (0 ..< side).map { top in
            (0 ..< side).map { left in
                guard let row = ranges.firstIndex(where: { $0.contains(top - above) }),
                      picture.rows.indices.contains(row),
                      let column = ranges.firstIndex(where: { $0.contains(left) })
                else { return 0 }
                return column < picture.rows[row] ? lit : unlit
            }
        }
    }

    /// Pixels as text: `#` lit, `+` an unlit cell (either strength), `.` clear, `?` anything else.
    static func art(_ alphas: [[UInt8]]) -> String {
        alphas.map { row in
            String(row.map { alpha -> Character in
                switch alpha {
                case 0: "."
                case lit: "#"
                case unlit(increasedContrast: false), unlit(increasedContrast: true): "+"
                default: "?"
                }
            })
        }.joined(separator: "\n")
    }
}
