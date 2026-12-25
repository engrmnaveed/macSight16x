// SPDX-License-Identifier: Apache-2.0

import Observation
@testable import SightPresentation
import Testing

/// A choice handed on to what follows it (docs/engineering/views.md §17.7): at once, then once for each turn in which
/// it changed, and no more once the follower is let go.
@Suite(.hangCeiling)
@MainActor
struct FollowingTests {
    @Observable @MainActor
    final class Choice {
        var number = 1
        var other = 1
    }

    @MainActor
    final class Taken {
        var numbers: [Int] = []
    }

    /// Lets what the change started run.
    private func settle() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }

    @Test func `the value is handed on at once, and after each change`() async {
        let (choice, taken) = (Choice(), Taken())
        let following = Following { choice.number } take: { taken.numbers.append($0) }
        #expect(taken.numbers == [1])
        choice.number = 2
        await settle()
        choice.number = 3
        await settle()
        #expect(taken.numbers == [1, 2, 3])
        withExtendedLifetime(following) {}
    }

    @Test func `changes of one turn are handed on as the latest, and none that ends where it began`() async {
        let (choice, taken) = (Choice(), Taken())
        let following = Following { choice.number } take: { taken.numbers.append($0) }
        choice.number = 2
        choice.number = 3
        await settle()
        choice.number = 9
        choice.number = 3
        choice.other = 7
        await settle()
        #expect(taken.numbers == [1, 3])
        withExtendedLifetime(following) {}
    }

    @Test func `let go, it hands nothing on`() async {
        let (choice, taken) = (Choice(), Taken())
        var following: Following<Int>? = Following { choice.number } take: { taken.numbers.append($0) }
        #expect(following != nil)
        following = nil
        choice.number = 2
        await settle()
        #expect(taken.numbers == [1])
    }
}
