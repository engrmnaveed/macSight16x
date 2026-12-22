// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads a filter as a capture scope (filter-language.md §12.2).
///
/// The filter's top-level parts must all match. Each must be about who (a tree of `actor:` and `session:` joined by
/// `and` and `or`) or about where (a tree of the narrowing keys). It walks the tree once from the left and throws at
/// the first term a scope cannot hold. It recurses as deep as the filter's tree, which the parser bounds
/// (`FilterLimits.depth`).
struct CaptureScopeReader {
    /// Who a part about who names: an actor whole, or one of its sessions.
    private struct Member: Hashable {
        let actor: CaptureActorID
        let session: SessionID?

        var subject: CaptureScope.Subject {
            session.map { .session($0) } ?? .actor(actor)
        }

        /// Whether the set has it, or has the whole of its actor.
        func isCovered(by members: Set<Member>) -> Bool {
            members.contains(self) || members.contains(Member(actor: actor, session: nil))
        }
    }

    /// What a part of the filter is about.
    private enum Part {
        case who(Set<Member>)
        case place
        /// Both at once, in an `and` that is not the filter's own. It is always refused: in an `or`, and at the top,
        /// where the parser leaves no `and` inside another.
        case both
    }

    private let candidates: CaptureCandidates
    /// How many terms were read.
    private var count = 0

    /// The scope a filter gives, or the first reason it gives none, with what may be offered instead.
    static func scope(
        of filter: Filter,
        among candidates: CaptureCandidates
    ) throws(CaptureScopeRefusal) -> CaptureScope {
        guard filter.subject == .connections else {
            throw CaptureScopeRefusal(.notConnections, terms: 0 ..< filter.termCount)
        }
        let parts: [FilterNode] = switch filter.root {
        case nil: []
        case let .all(parts): parts
        case let .some(node): [node]
        }
        do {
            return try scope(of: parts, among: candidates)
        } catch {
            guard case .knownLater = error.reason else { throw error }
            let kept = parts.filter { !$0.contains { $0.laterKey != nil } }
            let offer = try? scope(of: kept, among: candidates)
            throw CaptureScopeRefusal(error.reason, terms: error.terms, offer: offer)
        }
    }

    private static func scope(
        of parts: [FilterNode],
        among candidates: CaptureCandidates
    ) throws(CaptureScopeRefusal) -> CaptureScope {
        var reader = CaptureScopeReader(candidates: candidates)
        var who: (members: Set<Member>, terms: Range<Int>)?
        var narrowing: [FilterNode] = []
        for part in parts {
            let start = reader.count
            switch try reader.read(part, isNegated: false) {
            case let .who(members):
                who = who.map { (common($0.members, members), $0.terms.lowerBound ..< reader.count) }
                    ?? (members, start ..< reader.count)
            case .place:
                narrowing.append(part)
            case .both:
                throw CaptureScopeRefusal(.whoOrWhere, terms: start ..< reader.count)
            }
        }
        guard let who else { throw CaptureScopeRefusal(.nobodyNamed, terms: 0 ..< reader.count) }
        guard !who.members.isEmpty else { throw CaptureScopeRefusal(.nobodyInCommon, terms: who.terms) }
        if let reason = reader.refusal(ofSessionsIn: who.members) {
            throw CaptureScopeRefusal(reason, terms: who.terms)
        }
        return CaptureScope(
            account: candidates.account,
            subjects: Set(who.members.map(\.subject)),
            narrowing: Filter(subject: .connections, root: .joining(narrowing)),
            filter: Filter(subject: .connections, root: .joining(parts.map(\.namingActorsByIdentifier)))
        )
    }

    /// Who is in both.
    private static func common(_ first: Set<Member>, _ second: Set<Member>) -> Set<Member> {
        first.filter { $0.isCovered(by: second) }.union(second.filter { $0.isCovered(by: first) })
    }

    // MARK: The tree

    private mutating func read(_ node: FilterNode, isNegated: Bool) throws(CaptureScopeRefusal) -> Part {
        switch node {
        case let .term(term):
            defer { count += 1 }
            return try read(term, isNegated: isNegated)
        case let .not(part):
            return try read(part, isNegated: true)
        case let .all(parts):
            return try joined(parts, isNegated: isNegated, with: Self.common) ?? .both
        case let .any(parts):
            let start = count
            guard let part = try joined(parts, isNegated: isNegated, with: { $0.union($1) }) else {
                throw CaptureScopeRefusal(.whoOrWhere, terms: start ..< count)
            }
            return part
        }
    }

    /// The parts of an `and` or an `or` as one, or `nil` when they are not all about who or all about where.
    private mutating func joined(
        _ parts: [FilterNode],
        isNegated: Bool,
        with join: (Set<Member>, Set<Member>) -> Set<Member>
    ) throws(CaptureScopeRefusal) -> Part? {
        var who: Set<Member>?
        var places = 0
        var isMixed = false
        for part in parts {
            switch try read(part, isNegated: isNegated) {
            case let .who(members): who = who.map { join($0, members) } ?? members
            case .place: places += 1
            case .both: isMixed = true
            }
        }
        guard !isMixed else { return nil }
        guard let who else { return .place }
        return places == 0 ? .who(who) : nil
    }

    // MARK: Terms

    private func read(_ term: FilterTerm, isNegated: Bool) throws(CaptureScopeRefusal) -> Part {
        if let key = term.laterKey {
            throw refused(.knownLater(key))
        }
        switch term {
        case .host, .address, .port, .direction, .protocol:
            return .place
        case .actor where isNegated, .session where isNegated:
            throw refused(.everyoneExcept)
        case let .actor(name):
            return try .who([Member(actor: actor(name), session: nil)])
        case let .session(name):
            return try .who(sessions(name))
        case .process:
            throw refused(.programsOwnName)
        case .pid:
            throw refused(.reusedNumber)
        case .text, .tls, .verdict, .rule, .sent, .received, .bytes, .length, .duration, .has:
            // Only plain text comes here: the others are known later.
            throw refused(.plainText)
        }
    }

    /// A refusal of the term being read.
    private func refused(_ reason: CaptureScopeRefusal.Reason) -> CaptureScopeRefusal {
        CaptureScopeRefusal(reason, terms: count ..< count + 1)
    }

    /// The registry's identifier the text is, and nothing that only looks like it: no name, no star.
    private func actor(_ text: FilterText) throws(CaptureScopeRefusal) -> CaptureActorID {
        let scalars: [Unicode.Scalar]
        switch text {
        case let .exact(written), let .folded(written): scalars = written
        case .pattern: throw refused(.wildcard(.actor))
        }
        let entries = candidates.actors.filter { $0.id == text.actorID }
        guard let entry = entries.first else {
            throw refused(.unknownActor(suggestion: actor(named: scalars)))
        }
        if let reason = entries.lazy.compactMap(\.refusal).first {
            throw refused(reason)
        }
        return entry.id
    }

    /// The one actor whose entry has this name, whatever its capitals, if a recording may be for it.
    private func actor(named name: [Unicode.Scalar]) -> CaptureActorID? {
        let matcher = FilterTextMatcher(.folded(name))
        let named = candidates.actors.filter { matcher.matches($0.name) == .yes }
        guard let id = named.first?.id, named.allSatisfy({ $0.id == id && $0.refusal == nil }) else { return nil }
        return id
    }

    /// The running sessions known to be of the project the text names. Which of them may be recorded is asked when it
    /// is known which are left (`refusal(ofSessionsIn:)`): another part of the filter may name one agent's only.
    private func sessions(_ text: FilterText) throws(CaptureScopeRefusal) -> Set<Member> {
        if case .pattern = text {
            throw refused(.wildcard(.session))
        }
        let matcher = FilterTextMatcher(text)
        let named = candidates.sessions.filter { session in
            session.project.answer { $0.map(matcher.matches) ?? .no } == .yes
        }
        guard !named.isEmpty else { throw refused(.unknownSession) }
        return Set(named.map { Member(actor: $0.actor.id, session: $0.id) })
    }

    /// Why one of the sessions may not be recorded, or `nil` when all may.
    private func refusal(ofSessionsIn members: Set<Member>) -> CaptureScopeRefusal.Reason? {
        let named = Set(members.compactMap(\.session))
        for session in candidates.sessions where named.contains(session.id) {
            if let reason = session.account.captureRefusal(for: candidates.account) ?? session.actor.refusal {
                return reason
            }
        }
        return nil
    }
}

private extension FilterTerm {
    /// The term's key when what it asks is not known from a connection's record as it starts.
    var laterKey: FilterKey? {
        switch self {
        case .tls: .tls
        case .verdict: .verdict
        case .rule: .rule
        case .sent: .sent
        case .received: .received
        case .bytes: .bytes
        case .length: .length
        case .duration: .duration
        case .has: .has
        case .protocol(.tcp), .protocol(.udp), .protocol(.ipv4), .protocol(.ipv6): nil
        case .protocol: .protocol
        case .text, .actor, .process, .session, .host, .address, .port, .pid, .direction: nil
        }
    }
}

private extension FilterText {
    /// The registry identifier the text is, or `nil`: as it stands in quotes, with ASCII capitals folded without.
    var actorID: CaptureActorID? {
        switch self {
        case let .exact(scalars): CaptureActorID(String(String.UnicodeScalarView(scalars)))
        case let .folded(scalars):
            CaptureActorID(String(String.UnicodeScalarView(scalars.map(FilterScalars.asciiLowercased))))
        case .pattern: nil
        }
    }
}

private extension FilterNode {
    /// The parts joined by `and`: nothing for none, and the part itself for one.
    static func joining(_ parts: [FilterNode]) -> FilterNode? {
        parts.count > 1 ? .all(parts) : parts.first
    }

    /// Whether a term of the tree passes a test.
    func contains(where test: (FilterTerm) -> Bool) -> Bool {
        switch self {
        case let .term(term): test(term)
        case let .not(part): part.contains(where: test)
        case let .all(parts), let .any(parts): parts.contains { $0.contains(where: test) }
        }
    }

    /// The same tree with each actor that is an identifier written as one, bare and in lower case.
    var namingActorsByIdentifier: FilterNode {
        switch self {
        case let .term(.actor(text)):
            .term(.actor(text.actorID.map { .folded(Array($0.text.unicodeScalars)) } ?? text))
        case .term: self
        case let .not(part): .not(part.namingActorsByIdentifier)
        case let .all(parts): .all(parts.map(\.namingActorsByIdentifier))
        case let .any(parts): .any(parts.map(\.namingActorsByIdentifier))
        }
    }
}
