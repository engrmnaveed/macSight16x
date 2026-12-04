// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct NetworkKindsAnswerTests {
    static let en0 = ObservedString("en0")
    static let en7 = ObservedString("en7")
    static let utun4 = ObservedString("utun4")

    static let full = NetworkKindsAnswer(answered: [en0, en7, utun4], listed: [en0: .wifi, en7: .wired])

    @Test func `interfaces that go away are forgotten, with their kinds`() {
        var answer = Self.full
        answer.keepOnly([Self.en0, Self.utun4])
        #expect(answer == NetworkKindsAnswer(answered: [Self.en0, Self.utun4], listed: [Self.en0: .wifi]))
    }

    @Test func `a new answer replaces the last, for the interfaces it was asked about`() {
        let next = Self.full.updated(with: [Self.en0: .wifi], for: [Self.en0, Self.utun4], keepingPortsFor: 2)
        #expect(next == NetworkKindsAnswer(answered: [Self.en0, Self.utun4], listed: [Self.en0: .wifi]))
    }

    @Test func `a port left out while present is kept through two answers, then dropped`() {
        let names: Set<ObservedString> = [Self.en0, Self.en7, Self.utun4]
        let short: [ObservedString: NetworkInterfaceKind] = [Self.en0: .wifi]

        let once = Self.full.updated(with: short, for: names, keepingPortsFor: 2)
        #expect(once.listed[Self.en7] == .wired)
        #expect(once.misses == [Self.en7: 1])
        let twice = once.updated(with: short, for: names, keepingPortsFor: 2)
        #expect(twice.listed[Self.en7] == .wired)
        #expect(twice.misses == [Self.en7: 2])
        let thrice = twice.updated(with: short, for: names, keepingPortsFor: 2)
        #expect(thrice.listed[Self.en7] == nil)
        #expect(thrice.misses.isEmpty)
    }

    @Test func `an answer that lists the port again resets its count`() {
        let names: Set<ObservedString> = [Self.en0, Self.en7]
        let once = Self.full.updated(with: [Self.en0: .wifi], for: names, keepingPortsFor: 2)
        let back = once.updated(with: [Self.en0: .wifi, Self.en7: .wired], for: names, keepingPortsFor: 2)
        #expect(back.misses.isEmpty)
        #expect(back.listed[Self.en7] == .wired)
    }

    @Test func `an answer that says a port is something else is followed at once`() {
        let next = Self.full.updated(
            with: [Self.en0: .wifi, Self.en7: .other],
            for: [Self.en0, Self.en7],
            keepingPortsFor: 2
        )
        #expect(next.listed[Self.en7] == .other)
    }

    @Test func `a port that went away and came back is not kept by an answer that leaves it out`() {
        var answer = Self.full
        answer.keepOnly([Self.en0])
        let next = answer.updated(with: [Self.en0: .wifi], for: [Self.en0, Self.en7], keepingPortsFor: 2)
        #expect(next.listed[Self.en7] == nil)
    }
}
