// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightPolicy

/// The hold prompt's source in demo mode (`--demo-hold`; docs/engineering/views.md §12.14). No filter is there and
/// nothing real is held: the feed's own queue decides, as the filter's would, and a change to the policy is admitted
/// and compiled as the app does it, kept in memory, and neither stored nor sent.
///
/// So an answer takes the way it takes in the live product, `HoldAnswering`'s, up to the store and the filter.
@MainActor
public final class DemoHoldSource: HoldPromptSource {
    /// Makes the words of a prompt, or `nil` where none can be made.
    public typealias Words = @MainActor (HoldPrompt) -> HoldText?

    /// Compiles a policy under a generation, as the sample day compiles it.
    public typealias Compile = @Sendable (AdmittedPolicy, _ generation: UInt64) throws -> DecisionTable

    /// The feed, whose queue the answers go to.
    public weak var feed: HoldPromptFeed?

    /// The policy in force: the sample day's, with what the answers changed.
    private(set) var policy: AdmittedPolicy

    private let compiler: PolicyCompiler
    private let compile: Compile
    private let makeWords: Words
    private let clock: @MainActor () -> HoldMoment
    private var generation: UInt64

    /// Makes a source.
    ///
    /// - Parameters:
    ///   - policy: The policy in force when the hold came.
    ///   - compiler: What it is compiled with, and an answer worked out with.
    ///   - compile: Compiles a policy the answer changed.
    ///   - words: Makes a prompt's words, with the same compiler.
    ///   - clock: The demo's moment.
    public init(
        policy: AdmittedPolicy,
        compiler: PolicyCompiler,
        compile: @escaping Compile,
        words: @escaping Words,
        clock: @escaping @MainActor () -> HoldMoment
    ) {
        self.policy = policy
        self.compiler = compiler
        self.compile = compile
        makeWords = words
        self.clock = clock
        generation = policy.policy.generation
    }

    public var now: HoldMoment {
        clock()
    }

    public func words(of prompt: HoldPrompt) -> HoldText? {
        makeWords(prompt)
    }

    public func carryOut(_ answer: PromptAnswer, at moment: HoldMoment) async -> HoldAnswering.Result {
        let answering = HoldAnswering(
            compiler: compiler,
            compile: { [compile] in try await compile($0, self.nextGeneration()) },
            store: { _, _ in },
            send: { _ in },
            resolve: { try await self.resolve($0) }
        )
        let result = await answering.carryOut(answer, inForce: policy, at: moment.wall, newID: { UUID() })
        policy = result.policy
        return result
    }

    public func pause(_ actor: ActorRef, at _: HoldMoment) {
        feed?.update { queue, now in queue.pause(actor, at: now) }
    }

    /// The feed has gone, and the queue with it.
    private struct NoQueue: Error {}

    private func nextGeneration() -> UInt64 {
        generation += 1
        return generation
    }

    private func resolve(_ resolution: HoldResolution) throws -> HoldReply {
        var reply: HoldReply?
        feed?.update { queue, now in
            let made = queue.resolve(resolution, at: now, newHold: HoldID(rawValue: UUID()))
            reply = made
            return made.ends
        }
        guard let reply else { throw NoQueue() }
        return reply
    }
}
