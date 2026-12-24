// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightCore
@testable import SightUI
import Testing

/// The status lines the samples pass in (copy guide §4), the meter picture (A1) and the model's window.
struct GlanceModelTests {
    typealias Fix = VitalsFixture

    /// Sentences are composed outside `SightUI` and passed in; the fixed words are the view's (lead's ruling on
    /// M1-11). The samples carry the copy guide's sentences (§4).
    @Test func `the samples' status lines are the copy guide's`() {
        #expect(GlanceSamples.firstRun.status == GlanceStatus(sentence: "Vitals are live.", detail: nil))
        #expect(GlanceSamples.calm.status == GlanceStatus(sentence: "All quiet.", detail: "2 agents working."))
        #expect(GlanceSamples.states.status.detail == "This Mac is offline.")
    }

    @Test func `the footer and the first-run block use the frame's words and the product's name`() {
        #expect(GlanceText.openApp == "Open \(SightProduct.name)")
        #expect(GlanceText.pauseAgents == "Pause agents")
        #expect(GlanceText.turnOn == "Turn on")
        #expect(GlanceText.networkVisibilityTitle == "See who your Mac is talking to")
        #expect(GlanceText.networkVisibilityExplanation == """
        Sight can show which apps and agents are online, and where they connect. It needs your permission first.
        """)
    }

    /// F1, offline: the network tile shows nothing moving, not live rates. Being offline is said by the status
    /// lines; the rates are the sample's readings.
    @Test func `the states sample is offline as F1 draws it, with no rates moving`() throws {
        let model = GlanceSamples.states
        let network = try #require(model.tiles.first { $0.kind == .network })
        let shown = network.readouts(in: model.window, formatter: GlanceSamples.formatter).map(\.shown)
        let zero = try #require(GlanceSamples.formatter.compactByteRateQuantity(bytesPerSecond: 0))
        #expect(shown == [.quantity(zero), .quantity(zero)])
        #expect(zero.text == "0 KB/s")
    }

    @Test func `the calm meter of every mock-up lights one, two, two and three cells`() {
        let picture = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3)
        let lit = (0 ..< 4).map { row in (0 ..< 4).filter { picture.isLit(row: row, column: $0) } }
        #expect(lit == [[0], [0, 1], [0, 1], [0, 1, 2]])
    }

    @Test func `levels outside 0 to 4 are taken to the nearest end`() {
        #expect(MeterPicture(cpu: -2, memory: 9, network: 0, agents: 4).rows == [0, 4, 0, 4])
        #expect(!MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4).isLit(row: 4, column: 0))
        #expect(!MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4).isLit(row: 0, column: -1))
    }

    @Test func `the strip's window is the minute before now, and it draws at most four tiles`() {
        let tile = { (kind: GlanceVitalsTile.Kind) in
            GlanceVitalsTile(kind: kind, content: .single(Fix.metric(.fraction, Fix.flat(0.5))))
        }
        let model = GlanceVitalsModel(
            status: GlanceSamples.firstRunStatus,
            meter: MeterPicture(cpu: 1, memory: 2, network: 2, agents: 0),
            tiles: [tile(.cpu), tile(.memory), tile(.network), tile(.battery), tile(.disk)],
            now: Fix.now
        )
        #expect(model.window == Fix.window)
        #expect(model.tiles.map(\.kind) == [.cpu, .memory, .network, .battery])
    }
}

/// The meter's cells, apart from any drawing (A1): M1-10 draws the menu bar from the same mapping.
struct MeterCellTests {
    @Test func `at the menu bar size the cells are 3 pt with 1 pt gaps inside a 0.5 pt inset`() {
        let cells = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3).cells(multiple: 1)
        #expect(cells.count == 16)
        #expect(cells.map(\.rect.minX).prefix(4) == [0.5, 4.5, 8.5, 12.5])
        #expect(cells.map(\.rect.minY).enumerated().allSatisfy { $1 == 0.5 + CGFloat($0 / 4) * 4 })
        #expect(cells.allSatisfy { $0.rect.width == 3 && $0.rect.height == 3 })
        #expect(cells.map(\.rect.maxX).max() == 15.5) // 0.5 inset on the far side of the 16 pt glyph
    }

    @Test func `at twice the size it is the same glyph, scaled, 32 pt across`() {
        let small = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3).cells(multiple: 1)
        let large = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3).cells(multiple: 2)
        #expect(zip(small, large).allSatisfy { $1.rect == $0.rect.applying(CGAffineTransform(scaleX: 2, y: 2)) })
        #expect(large.map(\.rect.maxX).max() == 31)
    }

    /// Spike S5 §1, finding 1: the inset is rounded down to the device pixel grid, so at 1× the cells start at 0.
    @Test func `on a 1× display the menu bar glyph's inset is 0, on a 2× display 0.5 pt`() {
        let picture = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3)
        let oneX = picture.cells(multiple: 1, scale: 1)
        #expect(oneX.map(\.rect.minX).prefix(4) == [0, 4, 8, 12])
        #expect(oneX.map(\.rect.minY).enumerated().allSatisfy { $1 == CGFloat($0 / 4) * 4 })
        #expect(oneX.allSatisfy { $0.rect.width == 3 && $0.rect.height == 3 })
        #expect(oneX.map(\.isLit) == picture.cells(multiple: 1).map(\.isLit))
        #expect(picture.cells(multiple: 1, scale: 2) == picture.cells(multiple: 1))
    }

    /// The header meter's references (M1-11) were drawn with a 1 pt inset, which is already on the grid.
    @Test func `the 32 pt header meter keeps its 1 pt inset at every scale`() {
        let picture = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3)
        for scale: CGFloat in [1, 2, 3] {
            #expect(picture.cells(multiple: 2, scale: scale) == picture.cells(multiple: 2))
        }
        #expect(picture.cells(multiple: 2).first?.rect.origin == CGPoint(x: 1, y: 1))
    }

    @Test func `a scale below 1 or not finite is taken as 1`() {
        let picture = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3)
        for scale: CGFloat in [0, 0.5, -2, .infinity, .nan] {
            #expect(picture.cells(multiple: 1, scale: scale) == picture.cells(multiple: 1, scale: 1))
        }
    }

    @Test func `cells are lit from the left to each row's level, row by row`() {
        let cells = MeterPicture(cpu: 1, memory: 2, network: 2, agents: 3).cells(multiple: 2)
        let lit = cells.filter(\.isLit).map { [$0.row, $0.column] }
        #expect(lit == [[0, 0], [1, 0], [1, 1], [2, 0], [2, 1], [3, 0], [3, 1], [3, 2]])
        #expect(MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0).cells(multiple: 1).allSatisfy { !$0.isLit })
        let full = MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4).cells(multiple: 1)
        #expect(full.allSatisfy { $0.isLit })
    }

    // MARK: The rows a person chose (E2)

    @Test func `the picture has the rows chosen, in the order chosen`() {
        let levels = MeterLevels(cpu: 1, memory: 2, network: 7, agents: -3)
        #expect(MeterRow.allCases.map { levels[$0] } == [1, 2, 4, 0])
        #expect(MeterPicture(levels, showing: MeterRow.allCases).rows == [1, 2, 4, 0])
        #expect(MeterPicture(levels, showing: [.network, .cpu]).rows == [4, 1])
        #expect(MeterPicture(levels, showing: [.memory]).rows == [2])
    }

    /// Whichever rows are off, the cells keep their size and columns, every edge is on a pixel at 1× and at 2×, and as
    /// much is free above them as below.
    @Test(arguments: [1, 2, 3, 4], [1, 2] as [CGFloat])
    func `with rows off the others keep their size and stand in the middle`(count: Int, scale: CGFloat) throws {
        let whole = MeterPicture(cpu: 4, memory: 4, network: 4, agents: 4)
        let some = MeterPicture(
            MeterLevels(cpu: 4, memory: 4, network: 4, agents: 4), showing: Array(MeterRow.allCases.prefix(count))
        )
        for multiple: CGFloat in [1, 2] {
            let all = whole.cells(multiple: multiple, scale: scale)
            let cells = some.cells(multiple: multiple, scale: scale)
            #expect(cells.count == count * 4)
            #expect(cells.map(\.rect.minX) == Array(all.map(\.rect.minX).prefix(count * 4)))
            #expect(cells.allSatisfy { $0.rect.size == all[0].rect.size })
            let edges = cells.flatMap { [$0.rect.minY, $0.rect.maxY] }.map { $0 * scale }
            #expect(edges.allSatisfy { $0 == $0.rounded() })
            let (top, bottom) = try (#require(all.first).rect.minY, #require(all.last).rect.maxY)
            #expect(try #require(cells.first).rect.minY - top == bottom - #require(cells.last).rect.maxY)
        }
    }
}
