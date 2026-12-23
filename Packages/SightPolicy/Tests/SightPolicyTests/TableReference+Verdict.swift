// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// The plain evaluator over a table's records (policy-engine §2), written apart from `PolicyEvaluator.decide`.
///
/// It keeps no state while it goes. For whoever's limits are asked about, and for one scope they may be under, it
/// writes down every step in turn (`Turn`), whether or not an earlier one already answered; then the first that decides
/// is the answer, and the weightiest floor before it, if weightier, takes its place. Every record is looked at, names
/// are compared as text, and entries are matched by the model's own matching.
extension TableReference {
    /// One step's say.
    struct Turn {
        let finding: Finding
        var isFloor = false
        /// Whether a rule that names the session itself says it, or a grant that does is live beside it.
        var isSessionsOwn = false
        /// Whether another scope the member may be under says the same for another reason.
        var hasTwin = false
    }

    /// Whose limits are asked about.
    struct Member {
        let actor: ActorRef?
        var root: SessionRoot?
        var project: UUID?
        /// Whether `project` is certain. For a session it never is that there is none: no record can say so.
        var isProjectKnown = true
        var areBoundsKnown = true
        /// Whether the actor is macOS on doubtful ground.
        var isDoubtful = false
    }

    /// What one evaluation is asked.
    struct Asked {
        let destination: FlowDestination
        let signals: FlowSignals
        let moment: EvaluationMoment
        let own: Member
        /// The project that the flow gives for its own session, if any.
        let project: UUID?
        let mode: Mode
        /// Whether a browser that is no agent's made the flow: then nothing is ever new.
        let isBrowsers: Bool
    }

    func decide(_ flow: FlowKey, _ signals: FlowSignals, at moment: EvaluationMoment) -> Decision {
        let others = Decision(Finding(verdict: .pass, reason: .otherAccount), isPersonsWord: true)
        func inMode(_ mode: Mode) -> Decision {
            guard !flow.isOtherAccount else { return others }
            let members = members(flow.actor)
            var project: UUID?
            if case let .session(session) = flow.actor, case let .known(given) = session.project {
                project = given.rawValue
            }
            let asked = Asked(
                destination: flow.destination,
                signals: signals,
                moment: moment,
                own: members[0],
                project: project,
                mode: mode,
                isBrowsers: flow.historyIsNotKept && members[0].root == nil
                    && ![nil, .system].contains(members[0].actor)
            )
            return strictest(members, asked)
        }
        guard table.header.mode == .watch else { return inMode(table.header.mode) }
        return inMode(.watch).watched(inGuard: inMode(.guard))
    }

    private func strictest(_ members: [Member], _ asked: Asked) -> Decision {
        let own = answer(members[0], asked)
        var given: [Decision] = []
        for member in members.dropFirst() {
            let turn = own.isSessionsOwn ? namedStop(member, asked) : answer(member, asked)
            guard let turn, let root = member.root else { continue }
            // One limit of both is the session's own: a scope or a rule of the same agent, or a rule for everyone. A
            // rule is the same one whether or not it is certain that it covers each of them.
            var limit = turn.finding
            if limit.rule != nil {
                limit.isConfirmed = own.finding.isConfirmed
            }
            let isShared = limit == own.finding
                && (member.actor == members[0].actor || isForEveryone(turn.finding.rule))
            guard !isShared || turn.hasTwin || isLeft(turn.finding, to: member, asked) else { continue }
            let outer = Decision.Outer(root: root, reason: turn.finding.reason)
            given.append(Decision(turn.finding, outer: outer))
        }
        let outer = Self.strictest(given) { Int($0.verdict.rank) }
        let commands: [ReasonCode] = [.pausedActor, .pausedAllAgents, .rule]
        let isCommand = own.finding.verdict == .stop && commands.contains(own.finding.reason)
        guard let outer, outer.verdict.rank >= own.finding.verdict.rank, outer.verdict != .pass,
              outer.verdict != own.finding.verdict || !isCommand
        else { return Decision(own.finding, isPersonsWord: isPersonsWord(members, given: own, asked)) }
        return outer
    }

    /// Whether the scope that gave a finding, or having none, is still there for a member once an entry was added for
    /// the flow's own session. Nobody adds one for what a rule or a list of the scope says.
    private func isLeft(_ finding: Finding, to member: Member, _ asked: Asked) -> Bool {
        guard ![.rule, .never, .alwaysAsk].contains(finding.reason) else { return false }
        var left = scopes(member).map { $0.map { table.scopes[$0] } }
        let scopes = table.scopes.filter { Self.actor(table, $0.owner) == member.actor }
        if scopes.contains(where: { $0.project == asked.project }) {
            left.removeAll { $0.map { $0.project == asked.project } ?? false }
        } else if asked.project == nil {
            left.removeAll { $0 == nil }
        } else if member.isProjectKnown, member.areBoundsKnown, member.project == asked.project {
            left = []
        }
        return left.contains { $0.flatMap { $0.fromRegistry ? nil : ScopeID(rawValue: $0.id) } == finding.scope }
    }

    private func isForEveryone(_ rule: RuleID?) -> Bool {
        table.rules.contains { $0.subject == .everyone && RuleID(rawValue: $0.id) == rule }
    }

    /// The first of the strictest.
    private static func strictest<Value>(_ values: [Value], _ weight: (Value) -> Int) -> Value? {
        let most = values.map(weight).max()
        return values.first { weight($0) == most }
    }

    /// How much a finding weighs: by its verdict, and a Hold by a rule or by Always ask more than any other Hold.
    private static func weight(_ finding: Finding) -> Int {
        let isAskedFor = finding.verdict == .hold && [.rule, .alwaysAsk].contains(finding.reason)
        return Int(finding.verdict.rank) * 2 + (isAskedFor ? 1 : 0)
    }

    // MARK: Members

    /// The flow's own actor, then every session around it, from the flow's key and then from the table.
    func members(_ actor: FlowActor) -> [Member] {
        switch actor {
        case let .app(signature), let .possibleAgent(signature): return [Member(actor: signature.map(ActorRef.app))]
        case let .system(strength): return [Member(actor: .system, isDoubtful: strength != .observed)]
        case .program, .notKnown: return [Member(actor: nil)]
        case let .session(session):
            let record = record(session.root)
            var own = member(session.root)
            if case let .known(project) = session.project, own.project != project.rawValue {
                own.isProjectKnown = false
            }
            if !session.chain.isComplete || session.chain.leftOut != 0 {
                own.areBoundsKnown = false
            }
            var roots: [SessionRoot] = []
            for root in session.chain.sessions + (record?.outer ?? []).map({ Self.root(table, $0) })
                where root != session.root && !roots.contains(root)
            {
                roots.append(root)
            }
            return [own] + roots.map(member)
        }
    }

    private func record(_ root: SessionRoot) -> TableSession? {
        table.sessions.first { Self.root(table, $0.root) == root }
    }

    private func member(_ root: SessionRoot) -> Member {
        let actor = try! ActorRef.agent(key: root.agent)
        guard let record = record(root) else {
            return Member(actor: actor, root: root, isProjectKnown: false, areBoundsKnown: false)
        }
        return Member(
            actor: actor,
            root: root,
            project: record.project,
            isProjectKnown: record.project != nil,
            areBoundsKnown: record.isComplete && record.leftOut == 0
        )
    }

    // MARK: Turns

    /// What a member's limits give: the strictest over every scope it may be under.
    func answer(_ member: Member, _ asked: Asked) -> Turn {
        let answers = scopes(member).map { scope in
            Self.answer(ruleTurns(member, asked) + laterTurns(member, scope, asked))
        }
        var strictest = Self.strictest(answers) { Self.weight($0.finding) }!
        strictest.hasTwin = answers.contains { [finding = strictest.finding] in
            $0.finding.verdict == finding.verdict && $0.finding != finding
        }
        guard asked.mode == .watch, strictest.finding.verdict != .stop else { return strictest }
        return Turn(finding: Finding(verdict: .pass, reason: .watch), isSessionsOwn: strictest.isSessionsOwn)
    }

    /// The first turn that decides, or the weightiest floor before it if that weighs more. The last always decides.
    private static func answer(_ turns: [Turn]) -> Turn {
        let deciding = turns.firstIndex { !$0.isFloor }!
        let answer = turns[deciding]
        guard let floor = strictest(Array(turns[..<deciding]), { weight($0.finding) }),
              weight(floor.finding) > weight(answer.finding)
        else { return answer }
        return Turn(finding: floor.finding, isSessionsOwn: answer.isSessionsOwn)
    }

    private func pauseTurn(_ member: Member) -> Turn? {
        if table.paused.contains(where: { Self.actor(table, $0) == member.actor }) {
            return Turn(finding: Finding(verdict: .stop, reason: .pausedActor))
        }
        return table.header.allAgentsPaused && member.root != nil
            ? Turn(finding: Finding(verdict: .stop, reason: .pausedAllAgents)) : nil
    }

    /// Steps 1 to 3: the pause, every rule that matches, and the grant, which takes the place of every Hold. Where the
    /// grant names the session, every rule's say is the session's own.
    func ruleTurns(_ member: Member, _ asked: Asked) -> [Turn] {
        let grant = grantTurn(member, asked)
        var turns = pauseTurn(member).map { [$0] } ?? []
        for (index, rule) in table.rules.enumerated() {
            guard var turn = turn(index, rule, member, asked.destination) else { continue }
            if let grant {
                let isSessionsOwn = turn.isSessionsOwn || grant.isSessionsOwn
                if turn.finding.verdict == .hold {
                    guard !turn.isFloor else { continue }
                    turn = grant
                }
                turn.isSessionsOwn = isSessionsOwn
            }
            turns.append(turn)
        }
        return turns + (grant.map { [$0] } ?? [])
    }

    private func turn(_ index: Int, _ rule: TableRule, _ member: Member, _ destination: FlowDestination) -> Turn? {
        var isCertain = true
        var isSessionsOwn = false
        switch rule.subject {
        case .everyone: break
        case let .session(root):
            guard member.root == Self.root(table, root) else { return nil }
            isSessionsOwn = true
        case let .agentInProject(agent, project):
            guard member.root != nil, member.actor == Self.actor(table, agent),
                  !member.isProjectKnown || member.project == project
            else { return nil }
            isCertain = member.isProjectKnown
        case let .actor(actor):
            guard member.actor == Self.actor(table, actor) else { return nil }
            isCertain = !member.isDoubtful
        }
        guard let basis = strongest(ruleEntries[index], destination) else { return nil }
        let isConfirmed = basis == .confirmed && isCertain
        guard isConfirmed || rule.verdict != .pass else { return nil }
        return Turn(
            finding: Finding(
                verdict: rule.verdict,
                reason: .rule,
                isConfirmed: isConfirmed,
                rule: RuleID(rawValue: rule.id)
            ),
            isFloor: !isConfirmed && rule.verdict != .stop,
            isSessionsOwn: isSessionsOwn
        )
    }

    /// What still holds of a session around one that a rule or a grant names: its pause, and a Stop rule that names it.
    private func namedStop(_ member: Member, _ asked: Asked) -> Turn? {
        if let pause = pauseTurn(member) {
            return pause
        }
        let first = table.rules.enumerated().lazy.compactMap { index, rule -> Turn? in
            guard rule.subject != .everyone, let turn = turn(index, rule, member, asked.destination), !turn.isFloor
            else { return nil }
            return turn
        }.first
        return first?.finding.verdict == .stop ? first : nil
    }

    // MARK: Grants

    private func grantTurn(_ member: Member, _ asked: Asked) -> Turn? {
        guard !member.isDoubtful else { return nil }
        let held = table.grants.map { grant in
            let subject: Grant.Subject = switch grant.subject {
            case let .session(root): try! .session(root: Self.root(table, root))
            case let .actor(place): .actor(Self.actor(table, place))
            }
            let destination: Grant.Destination = switch grant.destination {
            case let .host(place): .host(Self.domain(table, place))
            case let .address(address): .address(address.internetAddress)
            }
            return try! Grant(
                id: GrantID(rawValue: grant.id),
                subject: subject,
                destination: destination,
                kind: grant.kind,
                issued: grant.issued,
                expires: grant.expires
            )
        }
        let live = (held + asked.moment.waitingGrants.prefix(64)).filter {
            $0.isLive(at: asked.moment.time) && $0.matches(asked.destination)
        }
        // A list of more than 1,024 may name any session.
        let isEnded = asked.moment.endedSessions.count > 1024
            || asked.moment.endedSessions.contains { $0 == member.root }
        let own = live.first { grant in
            guard case let .session(root) = grant.subject.kind else { return false }
            return root == member.root && !isEnded
        }
        let actors = live.first { grant in
            guard case let .actor(actor) = grant.subject.kind else { return false }
            return actor == member.actor
        }
        return (own ?? actors).map {
            Turn(finding: Finding(verdict: .pass, reason: .grant, grant: $0.id), isSessionsOwn: own != nil)
        }
    }

    // MARK: Scopes

    /// The scopes a member may be under, as places in the table, `nil` standing for none.
    func scopes(_ member: Member) -> [Int?] {
        let owned = table.scopes.indices.filter { Self.actor(table, table.scopes[$0].owner) == member.actor }
        let standard = owned.first { table.scopes[$0].project == nil }
        guard member.isProjectKnown, member.areBoundsKnown else {
            return [standard] + owned.filter { $0 != standard }
        }
        return [owned.first { member.project != nil && table.scopes[$0].project == member.project } ?? standard]
    }

    /// Steps 4 to 7 under one scope.
    func laterTurns(_ member: Member, _ scope: Int?, _ asked: Asked) -> [Turn] {
        guard asked.mode != .watch else { return [Turn(finding: Finding(verdict: .pass, reason: .watch))] }
        guard let scope else {
            guard member.root != nil else { return [Turn(finding: Finding(verdict: .pass, reason: .noScope))] }
            return [outside(nil, member, asked)]
        }
        let record = table.scopes[scope]
        let id = record.fromRegistry ? nil : ScopeID(rawValue: record.id)
        var turns: [Turn] = []
        for (list, reason) in [(0, ReasonCode.never), (1, .alwaysAsk)] {
            guard let basis = strongest(scopeLists[scope][list], asked.destination) else { continue }
            let verdict: Verdict = list == 0 ? .stop : .hold
            turns.append(Turn(
                finding: Finding(verdict: verdict, reason: reason, isConfirmed: basis == .confirmed, scope: id),
                isFloor: basis != .confirmed && verdict == .hold
            ))
        }
        let mayReach = scopeLists[scope][2].filter { basis($0, asked.destination) == .confirmed }
        let isNew = !asked.isBrowsers && signals(member, asked).newForActor != .notNew
        if mayReach.contains(where: { $0.entry.target != .anywhere }) || !mayReach.isEmpty && !isNew {
            turns.append(Turn(finding: Finding(verdict: .pass, reason: .inScope, scope: id)))
        } else if !mayReach.isEmpty {
            turns.append(newAnywhere(record, id, member, asked))
        }
        return turns + [outside(record, member, asked)]
    }

    private func newAnywhere(_ scope: TableScope, _ id: ScopeID?, _ member: Member, _ asked: Asked) -> Turn {
        let hasAddress = asked.destination.remote != .unknown(.notReported)
        let verdict: Verdict = switch scope.onNew {
        case .note: .note
        case .hold: .hold
        case .stop: .stop
        case .scored: hasAddress && scored(signals(member, asked)) != .hold ? .note : .hold
        }
        return Turn(finding: Finding(
            verdict: verdict,
            reason: hasAddress ? .inScopeNew : .destinationNotKnown,
            scope: id,
            onNew: scope.onNew
        ))
    }

    private func outside(_ scope: TableScope?, _ member: Member, _ asked: Asked) -> Turn {
        let id = scope.flatMap { $0.fromRegistry ? nil : ScopeID(rawValue: $0.id) }
        guard asked.mode != .lockdown else {
            return Turn(finding: Finding(verdict: .stop, reason: .lockdown, scope: id))
        }
        let signals = signals(member, asked)
        let hasAddress = asked.destination.remote != .unknown(.notReported)
        var given = [Finding(
            verdict: hasAddress ? scored(signals) : .hold,
            reason: hasAddress ? .scored : .destinationNotKnown,
            scope: id,
            onNew: scope?.onNew
        )]
        let raised: Verdict? = switch scope?.onNew {
        case .scored: .note
        case .note: signals.newForActor == .notNew || asked.isBrowsers ? nil : .note
        case .hold: .hold
        case .stop: .stop
        case nil: nil
        }
        if let raised {
            given.append(Finding(verdict: raised, reason: .onNewFloor, scope: id, onNew: scope?.onNew))
        }
        return Turn(finding: Self.strictest(given, Self.weight)!)
    }
}
