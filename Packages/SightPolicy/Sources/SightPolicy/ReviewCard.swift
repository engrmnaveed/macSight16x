// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// One thing to review: one actor, in one project, at one destination.
public struct ReviewLine: Sendable, Equatable {
    /// One item of a line.
    struct Part: Equatable {
        let item: ReviewItemID
        let target: AnswerTarget?
        let choices: PolicyReading.Choices
        let pauses: [ReviewPause]
    }

    /// The project whose scope an action changes, or `nil` for the actor's default scope.
    public let project: ProjectID?

    /// Where the flows went, as the person reads it: a service where one is known, else the host or the address. `nil`
    /// if that was not kept: the program is a browser (`docs/decisions.md` #98).
    public let destination: AnswerTarget?

    /// Which side opened them, or `nil` if where they went was not kept.
    public let direction: Observed<Direction>?

    fileprivate var parts: [Part]

    /// How many flows its items stand for.
    public fileprivate(set) var flows: Int

    /// When the first of them was seen.
    public let firstSeen: PolicyTime

    /// When the last of them was seen.
    public fileprivate(set) var lastSeen: PolicyTime

    /// The items it stands for, oldest first: one for each session and each host.
    public var items: [ReviewItemID] {
        parts.map(\.item)
    }

    /// What the person can do: whatever any of the items offers.
    public var offers: [ReviewAction] {
        ReviewAction.allCases.filter { action in parts.contains { $0.choices.offers.contains(action) } }
    }

    /// Why the line does not offer an action that would otherwise make sense: what the policy reads before its change.
    /// `nil` for one the line offers, and for one that is in effect already or that the policy cannot say.
    public func overruler(of action: ReviewAction) -> ReviewOverruler? {
        offers.contains(action) ? nil : parts.lazy.compactMap { $0.choices.overruled[action] }.first
    }

    /// The live grants that Stop would end, each once, which the words beside it must name: one for the whole agent
    /// holds in its other projects too.
    public var endedByStop: [Grant] {
        parts.flatMap(\.choices.ends).eachOnce()
    }

    /// The pauses that stop flows of these items now, each once. While there is one, no words may read as if what the
    /// person allows here passes.
    public var pauses: [ReviewPause] {
        parts.flatMap(\.pauses).eachOnce()
    }

    /// Where an action reaches, which the words on its control must name, or nothing for one the line does not offer.
    ///
    /// Add to scope and Stop reach what the line shows, which can be a whole service. A grant is for one host, so the
    /// other two reach only the hosts the items are about, each given once.
    public func reach(of action: ReviewAction) -> [AnswerTarget] {
        let offered = parts.filter { $0.choices.offers.contains(action) }
        guard let destination, !offered.isEmpty else { return [] }
        switch action {
        case .addToScope, .stop:
            return [destination]
        case .allowForSession, .allowForOneHour:
            return offered.compactMap(\.target).eachOnce()
        }
    }
}

/// Everything to review about one actor, newest first.
public struct ReviewCard: Sendable, Equatable {
    /// The actor, or `nil` for a program the policy cannot name.
    public let actor: ActorRef?

    /// The process of its newest line, which names a program that nothing else does.
    public let process: Observed<ProcessKey>

    /// Its lines, the newest first. A repeat never moves one.
    public fileprivate(set) var lines: [ReviewLine]

    /// What the person can do about them all at once: whatever any line offers. An action leaves the items that do not
    /// offer it.
    public var offers: [ReviewAction] {
        ReviewAction.allCases.filter { action in lines.contains { $0.offers.contains(action) } }
    }
}

public extension ReviewQueue {
    /// The queue as the person reads it: a card for each actor, with a line for each project and destination. The card
    /// with the newest line comes first.
    ///
    /// - Parameters:
    ///   - policy: The policy in force, which says what each action would do now.
    ///   - context: What else the actions are worked out from.
    func cards(in policy: Policy, _ context: ReviewContext) -> [ReviewCard] {
        let reading = PolicyReading(policy, context)
        var lines: [ReviewLine] = []
        var places: [LineKey: Int] = [:]
        var owners: [(key: CardKey, record: HoldRecord)] = []
        for item in items {
            let card = CardKey(item)
            let line = ReviewLine(item, reading)
            let key = LineKey(
                card: card, project: line.project, destination: line.destination, direction: line.direction
            )
            if let place = places[key] {
                lines[place].take(line)
            } else {
                places[key] = lines.count
                lines.append(line)
                owners.append((card, item.record))
            }
        }
        // The lines are in the order they were first seen, so reading them backwards puts the newest first.
        var cards: [ReviewCard] = []
        var cardPlaces: [CardKey: Int] = [:]
        for (line, owner) in zip(lines, owners).reversed() {
            if let place = cardPlaces[owner.key] {
                cards[place].lines.append(line)
            } else {
                cardPlaces[owner.key] = cards.count
                cards.append(ReviewCard(
                    actor: owner.record.actor.policyOwner, process: owner.record.process, lines: [line]
                ))
            }
        }
        return cards
    }
}

private extension ReviewLine {
    /// The line of one item.
    init(_ item: ReviewItem, _ reading: PolicyReading) {
        let reach = item.reach(in: reading.context)
        let service = reach?.target.service(with: reading.context.compiler)
        project = reach?.project
        destination = service.map(AnswerTarget.service) ?? reach?.target.answerTarget
        direction = reach?.target.direction
        parts = [Part(
            item: item.id,
            target: reach?.target.answerTarget,
            choices: reading.choices(for: item),
            pauses: reading.pauses(of: item.record.actor)
        )]
        flows = item.flows
        firstSeen = item.firstSeen
        lastSeen = item.lastSeen
    }

    /// Takes in a line with the same key, seen later.
    mutating func take(_ other: ReviewLine) {
        parts += other.parts
        let sum = flows.addingReportingOverflow(other.flows)
        flows = sum.overflow ? .max : sum.partialValue
        lastSeen = max(lastSeen, other.lastSeen)
    }
}

/// Whose card an item is on: the actor as the policy names it, else the program by its process, else its own.
private enum CardKey: Hashable {
    case actor(ActorRef)
    case subject(HoldSubject)
    case item(ReviewItemID)

    init(_ item: ReviewItem) {
        let record = item.record
        self = record.actor.policyOwner.map(CardKey.actor)
            ?? HoldSubject(record.actor, process: record.process).map(CardKey.subject)
            ?? .item(item.id)
    }
}

/// What makes two items one line.
private struct LineKey: Hashable {
    let card: CardKey
    let project: ProjectID?
    let destination: AnswerTarget?
    let direction: Observed<Direction>?
}
