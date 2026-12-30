// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightNet
import SightPolicy
import Testing

/// The sample day's hold and review queue as the tests read them.
enum SampleDayReview {
    /// The hold and the queue, made of the activity given or of the one with the bundled suffix list and registry.
    static func make(_ activity: DemoActivity? = nil, scenario: DemoScenario = Day.scenario) throws -> DemoReview {
        let activity = try activity ?? Activity.make(scenario: scenario)
        let registry = try #require(Bundled.registry)
        return try DemoReview(
            scenario: scenario,
            activity: activity,
            policy: SampleDayPolicy.make(activity, scenario: scenario),
            registry: registry,
            registryIdentity: #require(DataIdentity(
                sequence: UInt64(registry.sequence),
                digest: Array(SHA256.hash(data: Bundled.bytes("Resources/Registry/agents.json")))
            ))
        )
    }

    /// The one connection of the day to a host.
    static func connection(to host: String) throws -> ObservedConnection {
        let reached = Day.scenario.connections.filter { $0.hostName.knownValue?.name.untrusted == host }
        try #require(reached.count == 1)
        return reached[0]
    }

    /// The scope of a sample actor, by its name: Claude Code's for acme-api, whose session is the first of its two here
    /// and the only one that review is about.
    static func scope(of name: String, in policy: Policy) throws -> Scope {
        let actor = try #require(Day.scenario.actors.first { $0.name.untrusted == name })
        let demo = try SampleDayPolicy.make()
        let made = try SampleDayPolicy.scope(of: actor, in: demo)
        return try #require(policy.scopes.first { $0.id == made?.id })
    }

    /// The hosts of the note and of the hold, and the address of the stop: the guide's.
    static let telemetry = "telemetry.toolchain.example"
    static let held = "files.drop.example"
    static let stopped = InternetAddress.ipv4(203, 0, 113, 42)
}

/// The app's part in what the person does with the sample queue: an action, or its undoing, is worked out on the policy
/// in force, admitted and compiled, and only then taken (policy-engine §9). Nothing is stored and nothing is sent.
struct ReviewDesk {
    let demo: DemoPolicy
    let review: DemoReview
    let moment: Date
    private(set) var admitted: AdmittedPolicy
    private(set) var queue: ReviewQueue
    private(set) var holds: HoldQueue

    /// The sample day as it stands at a moment, before the person does anything about it.
    init(at moment: Date = Day.now) throws {
        demo = try SampleDayPolicy.make()
        review = try SampleDayReview.make()
        self.moment = moment
        admitted = demo.admitted
        queue = review.queue(through: moment)
        holds = review.holds(through: moment)
    }

    var policy: Policy {
        admitted.policy
    }

    var context: ReviewContext {
        review.context(at: moment)
    }

    var cards: [ReviewCard] {
        queue.cards(in: policy, context)
    }

    /// Takes an action on the items of these lines, or of all the lines there are.
    @discardableResult
    mutating func take(_ action: ReviewAction, on lines: [ReviewLine]? = nil) throws -> ReviewChange {
        let items = (lines ?? cards.flatMap(\.lines)).flatMap(\.items)
        return try store(queue.propose(action, for: items, context) { UUID() })
    }

    /// Undoes the last action. A failure if there is none.
    @discardableResult
    mutating func undo() throws -> ReviewChange {
        try store(#require(queue.proposeUndo(context)))
    }

    private mutating func store(_ proposal: ReviewProposal) throws -> ReviewChange {
        let change = try queue.change(policy, by: proposal)
        let changed = try review.compiler.admit(change.policy, changedFrom: admitted)
        _ = try review.compiler.compile(
            changed,
            generation: changed.policy.generation,
            sessions: review.sessions(at: moment),
            history: demo.history(before: moment)
        )
        admitted = changed
        for allowed in change.allowed {
            holds.allow(allowed)
        }
        try queue.accept(change)
        return change
    }

    /// Whether the scope of a sample actor lets a connection of the day through, by the policy's own matching.
    func isInScope(of name: String, _ host: String) throws -> Bool {
        let scope = try SampleDayReview.scope(of: name, in: policy)
        let record = try #require(Activity.records(Activity.make().inputs(through: Day.now)).last { record in
            try record.id == SampleDayReview.connection(to: host).id
        })
        let flow = try #require(DemoPlace(record)).flow
        let expansion = try DemoExpansion(knowledgeBase: Activity.make().knowledgeBase)
        return scope.use(.never, for: flow, expansion: expansion) == nil
            && scope.use(.mayReach, for: flow, expansion: expansion) == .decides
    }
}
