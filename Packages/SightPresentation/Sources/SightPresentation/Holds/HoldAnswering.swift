// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightPolicy

/// Carries out an answer to a hold, in the one order that never answers a hold with no policy to stand on, and never
/// leaves a change behind for an answer that was not taken (policy-engine §6, "The order").
///
/// An answer that lasts changes the policy first: the change is made, admitted and compiled, and only then stored,
/// sent, and the hold answered. A refusal on the way means no answer is sent. Where the answer is not taken after all,
/// the change is taken back in the same order. Keep stopped and Allow once change no policy.
///
/// It reads and writes nothing itself. Storing, sending and answering are the caller's: the store and the filter in
/// the live product (M3-14), nothing and a queue of its own in demo mode.
public struct HoldAnswering: Sendable {
    /// What came of an answer.
    public enum Outcome: Sendable, Equatable {
        /// The hold was answered, or the answer was not taken: the reply says which.
        case replied(HoldReply)
        /// No reply came, and nothing of the answer stands: the change it needs was refused, or could not be stored or
        /// sent, or nobody could be told of the answer. The hold waits on, if anything still holds it.
        case refused
        /// Nothing was changed, stored, sent or answered: with what the policy is compiled with now, an entry would be
        /// for something else than the step for the scope named. The hold waits on, and the step is read again.
        case mustReadAgain
    }

    /// An outcome, with the policy as it is left.
    public struct Result: Sendable, Equatable {
        /// What came of the answer.
        public let outcome: Outcome

        /// The policy in force from now on.
        public let policy: AdmittedPolicy

        /// Whether taking a change back failed on the way, so that what is stored or sent may still have it. The person
        /// is told that Sight keeps trying, so the caller does: before any other change it compiles, stores and sends
        /// `policy` again, until the store and the filter both have it, and then tells the panel (`HoldPanel.undone`).
        /// An answer that changes no policy says nothing of an earlier one's change.
        public let mustSendAgain: Bool
    }

    /// Compiles an admitted policy with what the app knows now, under a generation no table had before. Each call is
    /// for a table that may be sent.
    public typealias Compile = @Sendable (AdmittedPolicy) async throws -> DecisionTable

    /// Stores a policy with its table. It throws only if neither was stored.
    public typealias Store = @Sendable (AdmittedPolicy, DecisionTable) async throws -> Void

    /// Sends a table to the filter, and returns once the filter decides by it.
    public typealias Send = @Sendable (DecisionTable) async throws -> Void

    /// Answers the hold, and gives the reply. It throws only if the answer was not taken and will not be. Where the
    /// reply is lost on its way, the caller finds out what became of the hold before it returns: the person is told
    /// that nothing was allowed by the word of this alone.
    public typealias Resolve = @Sendable (HoldResolution) async throws -> HoldReply

    private let compiler: PolicyCompiler
    private let compile: Compile
    private let store: Store
    private let send: Send
    private let resolve: Resolve

    /// Makes one from what the policy is compiled with, and the steps that are the caller's. The prompt's words are
    /// made with the same compiler (`HoldText`), and made again when it changes (`HoldPanel.reworded`).
    public init(
        compiler: PolicyCompiler,
        compile: @escaping Compile,
        store: @escaping Store,
        send: @escaping Send,
        resolve: @escaping Resolve
    ) {
        self.compiler = compiler
        self.compile = compile
        self.store = store
        self.send = send
        self.resolve = resolve
    }

    /// Carries out an answer. The caller makes no other change to the policy until it returns; `HoldPanel` gives no
    /// second answer before that.
    ///
    /// - Parameters:
    ///   - answer: The answer, as the panel gave it.
    ///   - policy: The policy in force.
    ///   - moment: When the person chose.
    ///   - newID: Gives an identifier that was never used, for a grant or a scope.
    public func carryOut(
        _ answer: PromptAnswer,
        inForce policy: AdmittedPolicy,
        at moment: PolicyTime,
        newID: @Sendable () -> UUID
    ) async -> Result {
        switch answer.choice {
        case .keepStopped:
            await reply(to: answer, .keepStopped, inForce: policy)
        case .allowOnce:
            await reply(to: answer, .allowOnce(answer.prompt.flows), inForce: policy)
        case .allowForSession, .addToScope:
            await changeThenReply(to: answer, inForce: policy, at: moment, newID: newID)
        }
    }

    /// An answer that changes no policy.
    private func reply(
        to answer: PromptAnswer,
        _ resolution: HoldResolution.Answer,
        inForce policy: AdmittedPolicy
    ) async -> Result {
        let reply = try? await resolve(HoldResolution(answer.prompt, answer: resolution))
        return Result(outcome: reply.map(Outcome.replied) ?? .refused, policy: policy, mustSendAgain: false)
    }

    /// An answer that lasts. What an entry is for depends on the compiler, and the person's yes is to what they read:
    /// with another compiler than the step was worded with, an entry for one host could have become one for a whole
    /// service.
    private func changeThenReply(
        to answer: PromptAnswer,
        inForce policy: AdmittedPolicy,
        at moment: PolicyTime,
        newID: @Sendable () -> UUID
    ) async -> Result {
        if answer.choice == .addToScope, answer.prompt.reach(of: .addToScope, with: compiler) != answer.adding {
            return Result(outcome: .mustReadAgain, policy: policy, mustSendAgain: false)
        }
        let untouched = Result(outcome: .refused, policy: policy, mustSendAgain: false)
        let preset = answer.prompt.owner.map(compiler.startingPreset(of:)) ?? .custom
        let made = answer.prompt.change(
            for: answer.choice, at: moment, with: compiler, startingFrom: preset, newID: newID
        )
        guard let change = made,
              let changed = try? compiler.admit(policy.policy.applying(change), changedFrom: policy),
              let table = try? await compile(changed), await (try? store(changed, table)) != nil
        else { return untouched }

        let resolution: HoldResolution.Answer = switch change {
        case let .grant(grant): .allowForSession(grant)
        case .addition: .addToScope
        }
        guard await (try? send(table)) != nil,
              let reply = try? await resolve(HoldResolution(answer.prompt, answer: resolution))
        else { return await takeBack(changed, to: policy, .refused) }
        guard reply.result == .taken else { return await takeBack(changed, to: policy, .replied(reply)) }
        return Result(outcome: .replied(reply), policy: changed, mustSendAgain: false)
    }

    /// Puts what the policy said before the answer back, in the order a change is made in. It is a later version all
    /// the same, so its generation goes on rising, as after an undo in review (policy-engine §9). The table is sent
    /// even if the policy could not be stored: the filter then decides by what it had before the answer.
    private func takeBack(
        _ changed: AdmittedPolicy,
        to before: AdmittedPolicy,
        _ outcome: Outcome
    ) async -> Result {
        var restored = before.policy
        restored.generation = changed.policy.generation &+ 1
        // Admission reads no generation, so what was admitted before is again.
        let policy = (try? AdmittedPolicy(restored)) ?? before
        guard let table = try? await compile(policy) else {
            return Result(outcome: outcome, policy: policy, mustSendAgain: true)
        }
        let isStored = await (try? store(policy, table)) != nil
        let isSent = await (try? send(table)) != nil
        return Result(outcome: outcome, policy: policy, mustSendAgain: !isStored || !isSent)
    }
}
