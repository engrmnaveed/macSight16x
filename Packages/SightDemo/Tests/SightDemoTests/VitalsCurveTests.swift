// SPDX-License-Identifier: Apache-2.0

@testable import SightDemo
import Testing

struct VitalsCurveTests {
    /// 09:02, 09:32 and 10:02 on the sample day, as seconds from midnight.
    static let start = SampleDay.at(9, 2)
    static let middle = SampleDay.at(9, 32)
    static let end = SampleDay.now

    @Test func `with no ripple it passes through its anchors and is straight between them`() {
        let curve = VitalsCurve(seed: 1, [(Self.start, 10), (Self.middle, 40), (Self.end, 20)])
        #expect(curve.value(secondsBeforeNow: 3600) == 10)
        #expect(curve.value(secondsBeforeNow: 1800) == 40)
        #expect(curve.value(secondsBeforeNow: 0) == 20)
        #expect(curve.value(secondsBeforeNow: 2700) == 25)
        #expect(curve.value(secondsBeforeNow: 900) == 30)
    }

    @Test func `before its first anchor it holds the first value`() {
        let curve = VitalsCurve(seed: 1, [(Self.middle, 40), (Self.end, 20)])
        #expect(curve.value(secondsBeforeNow: 3599) == 40)
        #expect(curve.value(secondsBeforeNow: 86400) == 40)
    }

    @Test func `the anchors may be given in any order`() {
        let ordered = VitalsCurve(seed: 1, [(Self.start, 10), (Self.middle, 40), (Self.end, 20)])
        let shuffled = VitalsCurve(seed: 1, [(Self.end, 20), (Self.start, 10), (Self.middle, 40)])
        for second in stride(from: 0, through: 3600, by: 60) {
            #expect(ordered.value(secondsBeforeNow: second) == shuffled.value(secondsBeforeNow: second))
        }
    }

    @Test(arguments: [VitalsCurve.Ripple.absolute(3), .relative(0.25)])
    func `the ripple stays within its size and is zero at now`(ripple: VitalsCurve.Ripple) {
        let line = VitalsCurve(seed: 7, [(Self.start, 20), (Self.end, 12)])
        let curve = VitalsCurve(seed: 7, ripple: ripple, [(Self.start, 20), (Self.end, 12)])
        #expect(curve.value(secondsBeforeNow: 0) == 12)
        var moved = 0
        for second in 1 ... 3600 {
            let base = line.value(secondsBeforeNow: second)
            let size = switch ripple {
            case let .absolute(size): size
            case let .relative(share): base * share
            }
            let value = curve.value(secondsBeforeNow: second)
            #expect(abs(value - base) <= size)
            if value != base {
                moved += 1
            }
        }
        #expect(moved > 3500)
    }

    @Test func `values stay inside the bounds`() {
        let curve = VitalsCurve(seed: 3, ripple: .absolute(0.5), bounds: 0 ... 1, [(Self.start, 0), (Self.end, 1)])
        for second in 0 ... 3600 {
            #expect((0 ... 1).contains(curve.value(secondsBeforeNow: second)))
        }
        #expect(curve.value(secondsBeforeNow: 0) == 1)
    }

    @Test func `values are rounded to their step`() {
        let percents = VitalsCurve(seed: 4, step: .parts(100), [(Self.start, 0.94), (Self.end, 0.78)])
        let minutes = VitalsCurve(seed: 5, ripple: .absolute(90), step: .multiple(60), [
            (Self.start, 22560), (Self.end, 18720),
        ])
        for second in 0 ... 3600 {
            let percent = percents.value(secondsBeforeNow: second) * 100
            #expect(abs(percent - percent.rounded()) < 1e-9)
            #expect(minutes.value(secondsBeforeNow: second).truncatingRemainder(dividingBy: 60) == 0)
        }
        #expect(percents.value(secondsBeforeNow: 0) == 0.78)
        #expect(percents.value(secondsBeforeNow: 3600) == 0.94)
        #expect(minutes.value(secondsBeforeNow: 0) == 18720)
    }

    @Test func `the same curve gives the same values and another seed gives others`() {
        let anchors = [(Self.start, 5.0), (Self.end, 9.0)]
        let first = VitalsCurve(seed: 11, ripple: .absolute(1), anchors)
        let again = VitalsCurve(seed: 11, ripple: .absolute(1), anchors)
        let other = VitalsCurve(seed: 12, ripple: .absolute(1), anchors)
        var differ = 0
        for second in 1 ... 3600 {
            #expect(first.value(secondsBeforeNow: second) == again.value(secondsBeforeNow: second))
            if first.value(secondsBeforeNow: second) != other.value(secondsBeforeNow: second) {
                differ += 1
            }
        }
        #expect(differ > 3500)
    }

    @Test func `the noise is SplitMix64's mixing, from 0 up to 1`() {
        // The first number SplitMix64 gives from the seed 0, as its reference implementation computes it.
        #expect(VitalsCurve.mix(0x9E37_79B9_7F4A_7C15) == 0xE220_A839_7B1D_CDAF)
        var total = 0.0
        for second in 0 ..< 10000 {
            let noise = VitalsCurve.noise(seed: 21, second: second)
            #expect(noise >= 0 && noise < 1)
            total += noise
        }
        #expect(abs(total / 10000 - 0.5) < 0.02)
    }
}
