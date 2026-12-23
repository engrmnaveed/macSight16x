// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// Makes the words of a hold prompt from its facts (`HoldText`): who, what was tried, how many wait and where.
/// `HoldWording+Answers.swift` has what each answer does.
struct HoldWording {
    let facts: HoldPromptFacts
    let compiler: PolicyCompiler
    let knowledgeBase: DestinationKnowledgeBase
    let context: SentenceContext

    /// Where the flows go.
    let place: HoldPlace

    init(
        facts: HoldPromptFacts,
        compiler: PolicyCompiler,
        knowledgeBase: DestinationKnowledgeBase,
        context: SentenceContext
    ) {
        self.facts = facts
        self.compiler = compiler
        self.knowledgeBase = knowledgeBase
        self.context = context
        place = HoldPlace(
            facts.prompt.reach(of: .keepStopped, with: compiler),
            wasGivenName: !facts.prompt.first.key.destination.names.isEmpty,
            in: knowledgeBase
        )
    }

    var prompt: HoldPrompt {
        facts.prompt
    }

    var subject: Subject {
        facts.subject
    }

    var formatter: SightFormatter {
        context.formatter
    }

    // MARK: Who

    var who: HoldText.Who {
        HoldText.Who(
            name: Sentence(body: actor(atStart: true)),
            kind: shownKind,
            project: projectName.flatMap { $0.placedAlone(.project) }.map { Sentence(body: $0) },
            tool: tool.map { Sentence(body: HoldPromptKey.throughTool.text($0)) }
        )
    }

    /// What the words call the subject: a program where they say "a program left over from …'s session" or "a program
    /// that looks like part of macOS".
    private var shownKind: Subject.Kind {
        guard subject.acts else { return .program }
        return subject.kind == .system && subject.basis.strength != .observed ? .program : subject.kind
    }

    /// The subject, where a sentence says what it did.
    func actor(atStart: Bool) -> String {
        subject.actorPhrase(atStart: atStart, tool: nil, context: context)
    }

    /// The project's name as a sentence may show it, or `nil` when there is none or nothing readable is left of it.
    var projectName: SentenceName? {
        guard case let .known(name)? = facts.project else { return nil }
        let named = SentenceName(observed: name, reserved: context.reserved)
        return named.isReadable ? named : nil
    }

    /// The program beside "through", or `nil`: none is known apart from the subject's own, or its name holds a bracket
    /// and may not stand there (`ConnectionWording.fitsSlot`).
    private var tool: String? {
        guard case let .named(name) = facts.tool, ConnectionWording.fitsSlot(name) else { return nil }
        return Subject.toolPhrase(name, context: context)
    }

    // MARK: What was tried

    /// The prompt's one sentence. It gives an amount only where one is known. Where it is not known that this Mac
    /// opened the connection, no word says that the actor reached out (`NeutralKey`).
    var sentence: Sentence {
        let actor = actor(atStart: true)
        let there = place.phrase(atStart: false, context)
        let words = switch (direction, isUnderWay) {
        case (.known(.outbound), true):
            HeldKey.triedToSend.text(actor, amount, there)
        case (.known(.outbound), false):
            HeldKey.triedToReach.text(actor, there)
        case (.known(.inbound), false):
            HoldPromptKey.triedToConnect.text(place.phrase(atStart: true, context), self.actor(atStart: false))
        case (_, true):
            NeutralKey.hadAndTriedToSend.text(actor, CountPhrase.aConnection.text(), there, amount)
        case (.unknown, false):
            NeutralKey.had.text(actor, CountPhrase.aConnection.text(), there)
        }
        return Sentence(body: words)
    }

    var direction: Observed<Direction> {
        prompt.first.key.destination.direction
    }

    /// Whether the actor is known to have tried to send something: an amount is known, or the first flow was let
    /// through and held later.
    private var isUnderWay: Bool {
        if case .midFlow = prompt.first.amount {
            return true
        }
        return largestAmount != nil
    }

    /// The largest amount known that a flow tried to send; of the first flow, once none that waits has one. Never
    /// zero, which would read as nothing tried.
    private var largestAmount: UInt64? {
        var first: UInt64?
        if case let .midFlow(_, .known(attempted)) = prompt.first.amount {
            first = attempted
        }
        return [prompt.amounts.largestAttempted, first].compactMap(\.self).first { $0 > 0 }
    }

    /// "1.2 MB", or "data".
    private var amount: String {
        largestAmount.map(size) ?? ConnectionPhrase.data.text()
    }

    private func size(_ bytes: UInt64) -> String {
        formatter.byteSize(Int64(clamping: bytes))
    }

    // MARK: How many wait

    /// What there is to say of the flows that wait besides the sentence, a line each.
    var waiting: [Sentence] {
        ([gaveUp ?? count, amountsNotKnown, alreadySent, otherHolds] as [String?])
            .compactMap(\.self)
            .map { Sentence(body: $0) }
    }

    /// That every flow closed. The hold waits on, so that a retry can join it, and nothing says beforehand that a
    /// program may give up: only this line does, once it has.
    private var gaveUp: String? {
        guard prompt.flowsWaiting == 0 else { return nil }
        return HoldPromptKey.gaveUp.text(toolAtStart ?? actor(atStart: true))
    }

    private var toolAtStart: String? {
        guard case let .named(name) = facts.tool, ConnectionWording.fitsSlot(name) else { return nil }
        return SentenceName(observed: name, reserved: context.reserved).actorPhrase(atStart: true, slot: .tool)
    }

    private var count: String? {
        guard prompt.flowsWaiting > 1 else { return nil }
        let count = formatter.count(prompt.flowsWaiting)
        guard let ports = portList else { return HoldPromptKey.waiting.text(count) }
        let isOne = realPorts.count == 1 && !hasPortNotKnown
        return (isOne ? HoldPromptKey.waitingOnPort : .waitingOnPorts).text(count, ports)
    }

    /// The most ports the line has room for.
    static let mostPorts = 3

    private var realPorts: [UInt16] {
        prompt.ports.filter { $0 > 0 }
    }

    private var hasPortNotKnown: Bool {
        prompt.hasPortNotKnown || realPorts.count < prompt.ports.count
    }

    /// "443 and 8443", "22, 80, 443, and 29 more", "443 and others Sight can't tell", or `nil` when none is known. At
    /// most four parts, so that the line keeps its length however many flows join.
    private var portList: String? {
        let ports = realPorts
        guard !ports.isEmpty else { return nil }
        let room = ports.count > Self.mostPorts && hasPortNotKnown ? Self.mostPorts - 1 : Self.mostPorts
        var parts = ports.prefix(room).map { formatter.port(Int($0)) }
        if ports.count > room {
            parts.append(HoldPhrase.morePorts.text(formatter.count(ports.count - room)))
        }
        if hasPortNotKnown {
            parts.append(HoldPhrase.portsNotKnown.text())
        }
        return JoinPhrase.list(parts)
    }

    /// Every port, for the details, where the line had no room for them all.
    var everyPort: Sentence? {
        guard prompt.flowsWaiting > 1, realPorts.count > Self.mostPorts else { return nil }
        let ports = realPorts.map { formatter.port(Int($0)) }.joined(separator: ", ")
        return Sentence(body: HoldPromptKey.everyPort.text(ports))
    }

    private var amountsNotKnown: String? {
        prompt.flowsWaiting > 1 && prompt.amounts.hasNotKnown ? HoldPromptKey.amountsNotKnown.text() : nil
    }

    /// What had left before the hold. Of several flows the prompt knows the most that one of them had sent, so all of
    /// them had sent at least that.
    private var alreadySent: String? {
        let sent = prompt.amounts.mostAlreadySent
        guard sent > 0 else { return nil }
        return (prompt.flowsWaiting > 1 ? HoldPromptKey.atLeastAlreadySent : .alreadySent).text(size(sent))
    }

    private var otherHolds: String? {
        let others = prompt.alsoWaiting.count
        guard others > 0 else { return nil }
        return Plural.key(for: others, one: HoldPromptKey.oneMoreHold, other: .moreHolds).text(formatter.count(others))
    }

    // MARK: Where

    var placeRow: HoldText.Place {
        let isNew = place.canBeNew && facts.decision.signals.contains { $0.fact == .newForMac(historyComplete: true) }
        let caption = [place.facts(context), isNew ? HoldPromptKey.noContactBefore.text() : nil].compactMap(\.self)
        return HoldText.Place(
            name: Sentence(body: place.name(context)),
            service: place.serviceName().map { Sentence(body: $0) },
            caption: caption.isEmpty ? nil : Sentence(body: caption.joined(separator: " "))
        )
    }

    var wholeHost: InspectorField? {
        place.wholeHost(context).map { InspectorField(.host, .init($0)) }
    }

    /// The far end of the first flow. Others on the hold may have gone to another address of the same host.
    var address: InspectorField {
        guard case let .known(remote) = prompt.first.key.destination.remote else {
            return InspectorField(.addressAndPort, .notKnown())
        }
        let note = prompt.flowsWaiting > 1 ? HoldPromptKey.firstConnections.text() : nil
        return InspectorField(.addressAndPort, .init(remote.sentenceText(formatter: formatter), note: note))
    }
}
