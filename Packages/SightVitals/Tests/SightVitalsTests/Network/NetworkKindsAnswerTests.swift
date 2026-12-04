// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct NetworkKindsAnswerTests {
    static let en0 = ObservedString("en0")
    static let en7 = ObservedString("en7")
    static let utun4 = ObservedString("utun4")

    static let full = NetworkKindsAnswer(answered: [en0, en7, utun4], listed: [en0: .wifi, en7: .wired])
    static let short: Observed<[ObservedString: NetworkInterfaceKind]> = .known([en0: .wifi])

    /// The state after a request about `names` and its answer.
    static func asked(
        _ state: NetworkKindsAnswer,
        about names: Set<ObservedString>,
        answer: Observed<[ObservedString: NetworkInterfaceKind]>
    ) -> NetworkKindsAnswer {
        var state = state
        state.request(names)
        state.receive(answer, keepingPortsFor: 2)
        return state
    }

    @Test func `interfaces that go away are forgotten, with their kinds`() {
        var answer = Self.full
        answer.keepOnly([Self.en0, Self.utun4])
        #expect(answer == NetworkKindsAnswer(answered: [Self.en0, Self.utun4], listed: [Self.en0: .wifi]))
    }

    @Test func `a new answer replaces the last, for the interfaces it was asked about`() {
        let next = Self.asked(Self.full, about: [Self.en0, Self.utun4], answer: Self.short)
        #expect(next == NetworkKindsAnswer(answered: [Self.en0, Self.utun4], listed: [Self.en0: .wifi]))
    }

    @Test func `an unknown answer keeps the last good one and ends the request`() {
        let next = Self.asked(Self.full, about: [Self.en0, Self.en7], answer: .unknown(.notReported))
        #expect(next == Self.full)
        #expect(next.requested.isEmpty)
    }

    @Test func `a port left out while present is kept through two answers, then dropped`() {
        let names: Set<ObservedString> = [Self.en0, Self.en7, Self.utun4]

        let once = Self.asked(Self.full, about: names, answer: Self.short)
        #expect(once.listed[Self.en7] == .wired)
        #expect(once.misses == [Self.en7: 1])
        let twice = Self.asked(once, about: names, answer: Self.short)
        #expect(twice.listed[Self.en7] == .wired)
        #expect(twice.misses == [Self.en7: 2])
        let thrice = Self.asked(twice, about: names, answer: Self.short)
        #expect(thrice.listed[Self.en7] == nil)
        #expect(thrice.answered.contains(Self.en7))
        #expect(thrice.misses.isEmpty)
    }

    @Test func `an answer that lists the port again resets its count`() {
        let names: Set<ObservedString> = [Self.en0, Self.en7]
        let once = Self.asked(Self.full, about: names, answer: Self.short)
        let back = Self.asked(once, about: names, answer: .known([Self.en0: .wifi, Self.en7: .wired]))
        #expect(back.misses.isEmpty)
        #expect(back.listed[Self.en7] == .wired)
    }

    @Test func `an answer that says a port is something else is followed at once`() {
        let next = Self.asked(
            Self.full,
            about: [Self.en0, Self.en7],
            answer: .known([Self.en0: .wifi, Self.en7: .other])
        )
        #expect(next.listed[Self.en7] == .other)
    }

    @Test func `an interface that goes away while a request is out is not answered by it`() {
        var state = Self.full
        state.request([Self.en0, Self.en7, Self.utun4])
        // en7 goes away while the request is out, and is forgotten; then it comes back under the same name.
        state.keepOnly([Self.en0, Self.utun4])
        state.keepOnly([Self.en0, Self.en7, Self.utun4])
        #expect(state.requested == [Self.en0, Self.utun4])

        // The answer was produced while en7 was gone, so it leaves en7 out. It says nothing about the en7 now present.
        state.receive(Self.short, keepingPortsFor: 2)
        #expect(state.answered == [Self.en0, Self.utun4])
        #expect(state.listed[Self.en7] == nil)
        #expect(state.requested.isEmpty)
    }
}
