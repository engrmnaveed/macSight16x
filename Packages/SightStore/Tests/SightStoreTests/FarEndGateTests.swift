// SPDX-License-Identifier: Apache-2.0

import SightFlows
@testable import SightStore
import Testing

/// When what is stored of where things connected may be read (store.md §15.8).
struct FarEndGateTests {
    /// Why a read is refused at a point, or `nil` when it is not.
    private static func refusal(_ work: () throws -> Void) -> FlowReadError? {
        do {
            try work()
        } catch let error as FlowReadError {
            return error
        } catch {
            Issue.record(error)
        }
        return nil
    }

    private static func opened() -> FarEndGate {
        var gate = FarEndGate()
        gate.cleared(gate.close(for: .list))
        return gate
    }

    @Test func `it is closed until a first list was cleared by`() {
        var gate = FarEndGate()
        #expect(gate.clearing == .underWay && gate.isListOwed)
        #expect(Self.refusal { _ = try gate.begin() } == .clearing(.underWay))
        let turn = gate.close(for: .list)
        #expect(gate.clearing == .underWay && gate.isListOwed)
        gate.cleared(turn)
        #expect(gate.clearing == nil && !gate.isListOwed)
        #expect(Self.refusal { try gate.end(gate.begin()) } == nil)
    }

    @Test(arguments: FarEndGate.Clearing.allCases)
    func `a clearing that failed leaves it closed and says why, until the next succeeds`(
        clearing: FarEndGate.Clearing
    ) {
        var gate = Self.opened()
        gate.failed(gate.close(for: clearing), .noRoom(needed: 5))
        #expect(Self.refusal { _ = try gate.begin() } == .clearing(.failed(.noRoom(needed: 5))))
        let next = gate.close(for: clearing)
        #expect(gate.clearing == .underWay, "it is being tried again")
        gate.failed(next, .databaseFailed)
        #expect(gate.clearing == .failed(.databaseFailed))
        gate.cleared(gate.close(for: clearing))
        #expect(gate.clearing == nil)
    }

    /// The first of two lists says nothing about what the second holds.
    @Test func `only the clearing by the list named last opens it`() {
        var gate = Self.opened()
        let (first, second) = (gate.close(for: .list), gate.close(for: .list))
        gate.cleared(first)
        #expect(gate.clearing == .underWay && gate.isListOwed)
        gate.failed(first, .databaseFailed)
        #expect(gate.clearing == .underWay, "nor does it say how the second stands")
        gate.cleared(second)
        #expect(gate.clearing == nil)
    }

    /// Where whoever tries again fails after the first try was through, nobody would ever try once more.
    @Test func `another try is part of the same closing, and either opens it`() {
        var gate = Self.opened()
        #expect(gate.tryAgain() == nil && gate.clearing == nil, "nothing is owed")
        for clearing in FarEndGate.Clearing.allCases {
            let turn = gate.close(for: clearing)
            gate.failed(turn, .databaseFailed)
            #expect(gate.tryAgain() == turn)
            #expect(gate.clearing == .underWay)
            gate.cleared(turn)
            gate.failed(turn, .databaseFailed)
            #expect(gate.clearing == nil)
        }
        let (_, list) = (gate.close(for: .programs), gate.close(for: .list))
        #expect(gate.tryAgain() == list, "the list comes first")
        let newer = gate.close(for: .list)
        gate.cleared(list)
        #expect(gate.clearing == .underWay && gate.tryAgain() == newer)
    }

    /// It has looked at what the file held when it began.
    @Test func `a search that finds nothing opens what was closed by then, and no later closing`() {
        var gate = Self.opened()
        #expect(gate.turn(of: .programs) == nil && gate.turn(of: .list) == nil)
        let before = gate.close(for: .programs)
        #expect(gate.turn(of: .programs) == before)
        let later = gate.close(for: .programs)
        gate.cleared(before)
        #expect(gate.clearing == .underWay && gate.turn(of: .programs) == later)
        gate.cleared(later)
        #expect(gate.clearing == nil)
    }

    /// A clearing by a list looks for the programs too. What was found by the daily search says nothing about a list.
    @Test func `a list that was cleared by settles what the daily search found, and not the other way round`() {
        var gate = Self.opened()
        let (programs, list) = (gate.close(for: .programs), gate.close(for: .list))
        gate.cleared(programs)
        #expect(gate.isListOwed && gate.clearing != nil)
        gate.foundNoPrograms()
        #expect(gate.isListOwed && gate.clearing != nil)
        gate.failed(gate.close(for: .programs), .databaseFailed)
        #expect(gate.clearing == .underWay, "the list comes first")
        gate.cleared(list)
        #expect(gate.clearing == nil)
        gate.failed(gate.close(for: .programs), .databaseFailed)
        #expect(gate.clearing == .failed(.databaseFailed) && !gate.isListOwed)
        gate.foundNoPrograms()
        #expect(gate.clearing == nil)
    }

    /// It has what the file held before.
    @Test(arguments: FarEndGate.Clearing.allCases)
    func `a read during which it was closed gives nothing, though it is open again`(
        clearing: FarEndGate.Clearing
    ) throws {
        var gate = Self.opened()
        let begun = try gate.begin()
        #expect(Self.refusal { try gate.end(begun) } == nil)
        let turn = gate.close(for: clearing)
        #expect(Self.refusal { try gate.end(begun) } == .clearing(.underWay))
        gate.cleared(turn)
        #expect(Self.refusal { try gate.end(begun) } == .clearing(.underWay))
        #expect(Self.refusal { try gate.end(gate.begin()) } == nil)
    }
}
