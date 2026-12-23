// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Calling an agent a bot, or a bot an agent (docs/engineering/actors-and-agents.md §5). The program was recognized
// before and is recognized after, so nothing can have been missed, and nothing is said to be in doubt.

private typealias Fixture = ToldFixture

@Suite("Session engine: a change of kind")
struct SessionEngineToldKindTests {
    /// What the file says of the helper, and what the person said of it before and after.
    struct Change: CustomTestStringConvertible {
        var listing = ToldFixture.Listing.nothing
        var before: PersonsAnswer?
        var after: PersonsAnswer?

        var testDescription: String {
            "\(listing): \(before.map(String.init(describing:)) ?? "nothing said") to "
                + (after.map(String.init(describing:)) ?? "nothing said")
        }

        /// The key of the helper's sessions, which a change of kind leaves as it is.
        var key: AgentKey {
            listing == .nothing ? ToldFixture.told : ToldFixture.listed
        }

        /// The kind the helper's sessions have by an answer: the person's, and without one the file's.
        func kind(by answer: PersonsAnswer?) -> SessionKind {
            switch answer {
            case .agent: .agent
            case .bot: .bot
            case .app, nil: listing == .bot ? .bot : .agent
            }
        }

        /// The recognizer before the change, and the one after it.
        var recognizers: (before: ToldRecognizer, after: ToldRecognizer) {
            (ToldFixture.recognizer(listing, said: before), ToldFixture.recognizer(listing, said: after))
        }
    }

    /// Every way to change the kind of a program that is recognized before and after.
    static let ofKind = [
        Change(before: .agent, after: .bot), Change(before: .bot, after: .agent),
        Change(listing: .agent, after: .bot), Change(listing: .agent, before: .bot),
        Change(listing: .agent, before: .agent, after: .bot), Change(listing: .agent, before: .bot, after: .agent),
        Change(listing: .bot, after: .agent), Change(listing: .bot, before: .agent),
    ]

    /// Every way an answer adds a program to what is recognized, or takes one from it.
    static let ofWhatIsRecognized = [
        Change(after: .agent), Change(after: .bot), Change(before: .agent), Change(before: .bot),
        Change(before: .agent, after: .app), Change(before: .app, after: .bot),
        Change(listing: .agent, after: .app), Change(listing: .agent, before: .app),
        Change(listing: .agent, before: .app, after: .bot), Change(listing: .bot, before: .bot, after: .app),
    ]

    @Test(arguments: ofKind)
    func `a change of kind leaves nothing in doubt, and counts from the program's next run`(_ change: Change) throws {
        var scene = SessionEngineToldTests.Scene(change.recognizers.before)
        // One that is over by then, so that an answer kept is among those that could say they missed something.
        scene.world.tick()
        let over = scene.world.start(810, .curl, parent: scene.shell)
        scene.world.tick()
        scene.world.exit(over)
        scene.run()
        let before = scene.engine

        scene.change(to: change.recognizers.after)

        #expect(scene.engine.sessions == before.sessions)
        #expect(scene.engine.doubts == before.doubts)
        #expect(scene.engine.memory.registryChanges == 0)

        // From a shell that was open all along: the program's next run, and an agent that has nothing to do with it.
        scene.world.tick()
        let next = scene.world.start(710, .helper, parent: scene.shell)
        let unrelated = scene.world.start(820, .agent, parent: scene.shell)
        scene.run()

        let running = try #require(scene.engine.session(scene.helper, change.key))
        #expect(running.agent?.kind == change.kind(by: change.before))
        let anew = try #require(scene.engine.session(next, change.key))
        #expect(anew.agent?.kind == change.kind(by: change.after))
        #expect(scene.engine.session(unrelated) != nil)
        #expect(scene.engine.sessions.count == 4)
        #expect(scene.engine.sessions.values.allSatisfy { $0.chain.isComplete })
        #expect(scene.engine.doubts.values.allSatisfy { !$0 })
    }

    @Test(arguments: ofWhatIsRecognized)
    func `an answer that changes what is recognized does what a new file does`(_ change: Change) throws {
        var scene = SessionEngineToldTests.Scene(change.recognizers.before)

        scene.change(to: change.recognizers.after)

        #expect(scene.engine.memory.registryChanges == 1)
        #expect(!scene.engine.sessions.isEmpty)
        #expect(scene.engine.sessions.values.allSatisfy { !$0.chain.isComplete })
        scene.world.tick()
        let unrelated = scene.world.start(820, .agent, parent: scene.shell)
        scene.run()
        #expect(try !#require(scene.engine.session(unrelated)).chain.isComplete)
    }

    @Test func `a change of kind that comes with a new file is still a change of file`() {
        var scene = SessionEngineToldTests.Scene(Fixture.recognizer(said: .agent))

        scene.change(to: Fixture.recognizer(sequence: 2, said: .bot))

        #expect(scene.engine.memory.registryChanges == 1)
        #expect(scene.engine.sessions.values.allSatisfy { !$0.chain.isComplete })
    }

    @Test func `the seam has nothing to tell its readers of a change of kind`() {
        var world = EngineWorld()
        let shell = world.start(600, .shell)
        world.start(700, .helper, parent: shell)
        var seam = SessionSeam(engine: ToldEngine.fixture(Fixture.recognizer(said: .agent), opened: false))
        for event in [.resynchronized] + world.events {
            seam.apply(event)
        }
        seam.settle()
        seam.subscribe(1)
        while seam.next(for: 1) != nil {}

        seam.replaceRecognizer(Fixture.recognizer(said: .bot))
        seam.settle()

        #expect(seam.next(for: 1) == nil)
        #expect(seam.engine.recognizer.answer(about: Fixture.record(.helper)) == .bot)
    }
}
