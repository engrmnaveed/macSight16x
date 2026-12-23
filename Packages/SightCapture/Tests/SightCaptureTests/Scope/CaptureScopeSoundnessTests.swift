// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// A scope never takes in more than its filter picks, and leaves out no more than it says it does.
@Suite(.timeLimit(.minutes(2))) // limit: it only computes, so past this an input ran away
struct CaptureScopeSoundnessTests {
    static let seeds: Range<UInt64> = 0 ..< 20000

    @Test func `a scope takes in just the connections its filter picks that may be recorded`() throws {
        var made = 0
        var offered = 0
        var takenIn = 0
        var leftOut = 0
        var rootTakenIn = 0
        for seed in Self.seeds {
            var world = ScopeWorld(random: SeededGenerator(state: seed))
            let candidates = world.candidates
            let filter = Filter(subject: .connections, root: world.filter())
            let connections = (0 ..< 12).map { _ in world.connection() }
            let evaluator = FilterEvaluator(filter)
            do throws(CaptureScopeRefusal) {
                let scope = try CaptureScope(filter, among: candidates)
                made += 1
                for connection in connections {
                    let isPicked = evaluator.answer(for: connection.facts) == .yes
                    let isIn = connection.isIn(scope)
                    #expect(!isIn || isPicked && connection.mayBeRecorded, "seed \(seed): \(filter.text)")
                    // What the filter picks by who made it, and not by a name it shows, is not left out silently.
                    let isPickedByIdentity = evaluator.answer(for: connection.factsWithoutShownName) == .yes
                    #expect(isIn || !(isPickedByIdentity && connection.mayBeRecorded), "seed \(seed): \(filter.text)")
                    takenIn += isIn ? 1 : 0
                    rootTakenIn += isIn && connection.login == .root ? 1 : 0
                    leftOut += !isIn && isPicked ? 1 : 0
                }
                try Self.expectPrintsAsItself(scope, filter, candidates, seed)
            } catch {
                guard let offer = error.offer else { continue }
                offered += 1
                for connection in connections where connection.mayBeRecorded {
                    // Wider than the filter, never another set of connections.
                    let isPicked = evaluator.answer(for: connection.factsWithoutShownName) == .yes
                    #expect(!isPicked || connection.isIn(offer), "seed \(seed): \(filter.text)")
                }
                #expect(connections.allSatisfy { !$0.isIn(offer) || $0.mayBeRecorded }, "seed \(seed)")
                try Self.expectPrintsAsItself(offer, filter, candidates, seed)
            }
        }
        // Each happens often, so neither rule is kept by making no scopes or by scopes that take in nothing.
        #expect(made > 4000)
        #expect(offered > 300)
        #expect(takenIn > 2000)
        #expect(leftOut > 1000)
        #expect(rootTakenIn > 500)
    }

    /// The printed scope is a filter no longer than the one it came from, and gives the same scope.
    static func expectPrintsAsItself(
        _ scope: CaptureScope,
        _ filter: Filter,
        _ candidates: CaptureCandidates,
        _ seed: UInt64
    ) throws(CaptureScopeRefusal) {
        guard let text = scope.text, let again = try? Filter(parsing: text, for: .connections) else {
            Issue.record("seed \(seed): the scope does not print as a filter")
            return
        }
        #expect(text.utf8.count <= filter.text.utf8.count, "seed \(seed): \(text)")
        #expect(try CaptureScope(again, among: candidates) == scope, "seed \(seed): \(text)")
    }

    /// Whatever a project is called, its copied name picks its own session and no other.
    @Test func `a session is picked by its whole name, whatever is in it`() throws {
        for seed in UInt64(0) ..< 3000 {
            var random = SeededGenerator(state: seed)
            let name = HostileText.name(using: &random)
            let others = [name + "x", "x" + name, String(name.unicodeScalars.dropLast()), "*", "and", "acme-api"]
            let sessions = ([name] + others.filter { scalars($0) != scalars(name) }).enumerated().map { index, name in
                SampleCandidates.session(UInt8(index), SampleCandidates.claude, SampleCandidates.project(name))
            }
            let candidates = CaptureCandidates(actors: [], sessions: sessions)
            let copied = try Filter.copiedText(.session, ObservedString(name))
            let made = try scope(copied + " port:443", among: candidates)
            #expect(made.subjects == [.session(sessionID(0))], "seed \(seed)")
            #expect(try scope(#require(made.text), among: candidates) == made, "seed \(seed)")
        }
    }
}

/// A connection with the truth about who made it, beside what a filter reads of it.
struct ScopedConnection {
    let facts: FilterConnection
    let factsWithoutShownName: FilterConnection
    /// The registry entry a signature proves, if one does.
    let actor: CaptureActorID?
    let kind: CaptureCandidates.Kind
    let session: SessionID?
    /// Whom the program that made it runs as.
    let login: SampleLogin
    /// Whether it is another person's: as its session is, or as its program is outside one.
    let isAnotherPersons: Observed<Bool>

    /// Whether anything of it may be recorded, whatever a scope says.
    var mayBeRecorded: Bool {
        isAnotherPersons != .known(true) && actor != nil && (kind == .agent || kind == .bot)
    }

    /// Whether it is in a scope, read straight from what `CaptureScope` says it means.
    func isIn(_ scope: CaptureScope) -> Bool {
        let isNamed = scope.subjects.contains { subject in
            switch subject {
            case let .actor(id): id == actor
            case let .session(id): id == session
            case .connection: false
            }
        }
        return isAnotherPersons != .known(true) && isNamed
            && FilterEvaluator(scope.narrowing).answer(for: facts) == .yes
    }
}

/// Makes candidates, filters and connections of few names, so that they often meet.
struct ScopeWorld {
    var random: SeededGenerator
    let candidates: CaptureCandidates

    static let agents = [("one", "One Agent"), ("two", "Two"), ("bot", "Bot")]
    static let projects = ["api", "API", "site"]

    init(random: SeededGenerator) {
        var random = random
        let agents = Self.agents.map { SampleCandidates.actor($0.0, $0.1, .known($0.0 == "bot" ? .bot : .agent)) }
        let others = [
            SampleCandidates.actor("path", "Path", signed: false),
            SampleCandidates.actor("web", "Web", .known(.browser)),
            SampleCandidates.actor("app", "App", .known(.app)),
        ]
        // Sometimes another person runs an agent too, or a session's agent is known only by its path.
        let sessions = (0 ..< UInt8(random.below(6))).map { number in
            SampleCandidates.session(
                number,
                random.chance(95) ? random.pick(agents) : others[0],
                SampleCandidates.project(random.pick(Self.projects)),
                random.chance(5) ? random.pick([.anotherPerson, .anotherPersonsRoot])
                    : random.pick([.own, .own, .own, .root, .notKnown])
            )
        }
        candidates = CaptureCandidates(actors: agents + others, sessions: sessions)
        self.random = random
    }

    // MARK: Filters

    /// Parts about who, about where, and now and then about anything, side by side.
    mutating func filter() -> FilterNode? {
        let parts = (0 ..< random.below(4)).map { index in
            let roll = random.below(100)
            return tree(depth: 0) { world in
                roll < (index == 0 ? 85 : 20) ? world.who() : roll < 88 ? world.place() : world.anything()
            }
        }
        // Side by side parts of an `and` are its own parts, as the parser makes them.
        let flat = parts.flatMap { part in
            guard case let .all(inner) = part else { return [part] }
            return inner
        }
        return flat.count > 1 ? .all(flat) : flat.first
    }

    private mutating func tree(depth: Int, _ term: (inout ScopeWorld) -> FilterTerm) -> FilterNode {
        guard depth < 2, random.chance(35) else {
            let node = FilterNode.term(term(&self))
            return random.chance(8) ? .not(node) : node
        }
        let isOr = depth == 0 ? random.chance(70) : random.chance(50)
        let parts = (0 ..< 2).flatMap { _ -> [FilterNode] in
            switch (tree(depth: depth + 1, term), isOr) {
            case let (.any(inner), true), let (.all(inner), false): inner
            case let (node, _): [node]
            }
        }
        return isOr ? .any(parts) : .all(parts)
    }

    private mutating func who() -> FilterTerm {
        if random.chance(60) {
            let (id, name) = random.pick(Self.agents)
            guard random.chance(90) else {
                return .actor(.folded(scalars(random.pick([name, "path", "web", "app", "nobody"]))))
            }
            let typed = random.pick([id, id.uppercased()])
            return .actor(random.chance(30) ? .exact(scalars(id)) : .folded(scalars(typed)))
        }
        let project = scalars(random.pick(Self.projects))
        return .session(random.chance(50) ? .folded(project) : .exact(project))
    }

    private mutating func place() -> FilterTerm {
        switch random.below(5) {
        case 0: .host(.name(HostName(ObservedString(random.pick(["a.example", "b.example"])))!))
        case 1: .port(FilterComparison(random.pick(FilterRelation.allCases), random.pick([53, 443])))
        case 2: .direction(random.pick(Direction.allCases))
        case 3: .protocol(random.pick([.tcp, .udp, .ipv4, .ipv6]))
        default: .address(AddressPrefix(address: .ipv4(203, 0, 113, 0), length: random.pick([24, 32]))!)
        }
    }

    private mutating func anything() -> FilterTerm {
        random.pick([
            .sent(FilterComparison(.greater, 1000)), .verdict(.held), .has(.host), .process(.folded(scalars("one"))),
            .pid(47102), .text(.folded(scalars("one"))), .protocol(.dns), .tls(.notUsed),
        ])
    }

    // MARK: Connections

    /// A connection of an agent in a session or outside one, of an app or a browser, or of a program that shows
    /// another's name or identifier as its own.
    mutating func connection() -> ScopedConnection {
        let session = random.chance(60) && !candidates.sessions.isEmpty ? random.pick(candidates.sessions) : nil
        let actor = session?.actor ?? random.pick(candidates.actors)
        let isLiar = session == nil && random.chance(25)
        let (id, name) = random.pick(Self.agents)
        // Inside a session a program may run as anyone, and is still the session's.
        let login = random.pick(SampleLogin.allCases)
        var facts = SampleConnection.facts { record in
            record.transport = random.pick([.tcp, .udp, .other])
        }
        let identifier = isLiar ? nil : ObservedString(actor.id.text)
        facts.session = .known(session.flatMap { session in
            guard case let .known(project) = session.project else { return nil }
            return project
        })
        facts.hostName = random.chance(70) ? .known(ObservedString(random.pick(["a.example", "b.example"])))
            : .unknown(.notReported)
        facts.farPort = random.chance(90) ? .known(.one(random.pick([53, 443]))) : .unknown(.notReported)
        facts.farAddress = .known(.one(.ipv4(203, 0, 113, UInt8(random.below(2)))))
        facts.direction = random.chance(90) ? .known(random.pick(Direction.allCases)) : .unknown(.notReported)
        var plain = facts
        // The identifier alone, and for a liar no name at all.
        plain.actor = identifier.map { .known(FilterActorNames(shown: $0, identifier: $0)) }
            ?? .unknown(.notReported)
        let shown = isLiar ? ObservedString(random.pick([id, name])) : actor.name
        facts.actor = .known(FilterActorNames(shown: shown, identifier: identifier))
        var kind = CaptureCandidates.Kind.app
        if case let .known(known) = actor.kind, !isLiar {
            kind = known
        }
        return ScopedConnection(
            facts: facts,
            factsWithoutShownName: plain,
            actor: isLiar || !actor.isRecognizedBySignature ? nil : actor.id,
            kind: kind,
            session: session?.id,
            login: login,
            isAnotherPersons: session?.isAnotherPersons ?? login.isAnotherPersons
        )
    }
}
