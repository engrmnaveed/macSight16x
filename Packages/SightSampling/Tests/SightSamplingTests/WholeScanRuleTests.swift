// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightSampling
import Testing

/// Which looks read every process whole: the five-second grid, and none longer apart than that grid allows.
struct WholeScanRuleTests {
    static func seconds(_ value: Double) -> Duration {
        .milliseconds(Int64((value * 1000).rounded()))
    }

    @Test func `with nothing to compare with, every look reads whole`() {
        var rule = WholeScanRule()
        #expect(rule.isWhole(slot: .seconds(3), hasBaseline: false))
        #expect(rule.isWhole(slot: .seconds(3), hasBaseline: true))
        rule.noteWholeScan(at: .seconds(3))
        #expect(rule.isWhole(slot: .seconds(4), hasBaseline: false))
        #expect(!rule.isWhole(slot: .seconds(4), hasBaseline: true))
    }

    @Test func `watched at one second, the looks on the five-second grid read whole and the rest compare`() {
        var rule = WholeScanRule()
        var whole: [Int] = []
        for second in 0 ... 20 {
            let slot = Duration.seconds(second)
            if rule.isWhole(slot: slot, hasBaseline: second > 0) {
                whole.append(second)
                rule.noteWholeScan(at: slot)
            }
        }
        #expect(whole == [0, 5, 10, 15, 20])
        #expect(WholeScanRule.grid == LookScheduler.backgroundInterval)
    }

    @Test func `a look that skipped the grid's slot reads whole at once, and the grid holds after it`() {
        var rule = WholeScanRule()
        rule.noteWholeScan(at: .zero)
        // The look for slot 5 came late, at slot 6: more than the grid after the last whole scan.
        #expect(!rule.isWhole(slot: .seconds(4), hasBaseline: true))
        #expect(rule.isWhole(slot: .seconds(6), hasBaseline: true))
        rule.noteWholeScan(at: .seconds(6))
        #expect(!rule.isWhole(slot: .seconds(9), hasBaseline: true))
        #expect(rule.isWhole(slot: .seconds(10), hasBaseline: true))
        // A whole scan whose list failed is not noted, so the next look reads whole too.
        #expect(rule.isWhole(slot: .seconds(12), hasBaseline: true))
    }

    @Test func `the scheduler gives each look its own slot on the grid`() {
        var scheduler = LookScheduler()
        #expect(scheduler.beginLook(at: Self.seconds(0.1))?.slot == .zero)
        scheduler.endLook(at: Self.seconds(0.2))
        // On time for slot 5.
        #expect(scheduler.beginLook(at: Self.seconds(5.1))?.slot == .seconds(5))
        scheduler.endLook(at: Self.seconds(5.2))
        // Late: its slot is the grid's latest at or before it.
        #expect(scheduler.beginLook(at: Self.seconds(17))?.slot == .seconds(15))
        scheduler.endLook(at: Self.seconds(17.1))
        scheduler.setConnectionAttention(Attention(isWatched: true, focus: []), at: Self.seconds(17.2))
        let due = scheduler.nextDue() ?? .zero
        #expect(scheduler.beginLook(at: due)?.slot == .seconds(18))
    }
}
