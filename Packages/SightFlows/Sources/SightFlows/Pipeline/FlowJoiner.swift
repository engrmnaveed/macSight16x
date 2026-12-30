// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore

/// Joins a connection to who made it: from the seam's answer and the records behind it to what the store keeps.
struct FlowJoiner: Sendable {
    /// What the join was made under, which the answer does not say.
    struct Circumstances: Sendable {
        /// How it was made, but for what the answer says itself.
        var joinFlags: JoinFlags = []

        /// Whether the root of the answer's session runs, where the session feed says so.
        var rootRunning: FlowFact<Bool>?

        /// The program of the answer's session, where the pipeline knows it already.
        var rootProgram: FlowRootProgram?
    }

    /// The person's own account.
    let personUserID: UInt32

    /// The agents of the registry in use.
    var agents: FlowAgents

    /// The list of browsers in use.
    var browsers: BrowserList

    /// Who a connection of `process` is attributed to. With no answer nothing is known of who made it. The flags
    /// `provisional` and `mayHaveLostSession` are the answer's to say.
    ///
    /// The answer's word for the actor stands, with one exception. The resolver goes by places and knows no list of
    /// browsers, so of a program that somebody put into a browser, or that a browser started, it says that it is that
    /// browser. Where the program is known not to be the browser's, it is an actor of its own (`itsOwn(_:_:)`).
    func attribution(
        of process: FlowFact<ProcessKey>,
        _ answer: FlowAnswer,
        _ circumstances: Circumstances
    ) throws(FlowValueRefusal) -> FlowAttribution {
        guard case let .known(key) = process else {
            // The provider names no process for it, so nothing will ever say who made it.
            let reason = process.unknownCode?.reason ?? .notReported
            return try notKnown(reason, process: nil, joinFlags: circumstances.joinFlags)
        }
        guard let given = answer.answer else {
            var joinFlags = circumstances.joinFlags
            joinFlags.insert(.provisional)
            return try notKnown(.notReported, process: Self.unread(key), joinFlags: joinFlags)
        }
        var joinFlags = circumstances.joinFlags
        // A revision is the last word, though an answer that names a browser may come before the final one.
        if !answer.isFinal, !joinFlags.contains(.revised) {
            joinFlags.insert(.provisional)
        }
        if given.mayHaveLostSession, given.attribution.session == nil {
            joinFlags.insert(.mayHaveLostSession)
        }
        let program = if let record = answer.records.first {
            try stored(record)
        } else {
            try Self.unread(key)
        }
        let session = given.attribution.session
        let agent = session.flatMap { agents.agent($0.agent) }
        return try FlowAttribution(
            itsOwn(given.attribution, program),
            sessionKind: agent?.kind,
            registryName: agent?.name,
            rootProgram: session.map {
                FlowRootProgram(given.rootProgram ?? .notKnown, of: $0).completed(by: circumstances.rootProgram)
            },
            process: program,
            rootRunning: session.map { rootRunning($0, answer.records, circumstances) },
            joinFlags: joinFlags,
            tool: Self.tool(given.attribution, program)
        )
    }

    /// The answer with the program itself as the actor, by its path, where the answer names an app in a listed place
    /// and the program is known not to be that browser's. Under the browser's name nobody would be told where it
    /// connects: no page tells that of a browser. Any other answer stays as it is, since what may not be told is the
    /// browser's.
    private func itsOwn(_ given: Attribution, _ process: FlowProcess) -> Attribution {
        let actor = ActorKey(of: given.actor)
        guard browsers.holds(actor), case let .known(path) = process.path,
              BrowserRule.decision(for: process.program, of: actor, in: browsers).isKept
        else { return given }
        return Attribution(
            process: given.process,
            actor: .program(path: path),
            enclosing: nil,
            link: .itself,
            walkEnd: given.walkEnd,
            responsibility: given.responsibility
        )
    }

    /// What the store keeps of a process. The one place of the pipeline that says whose account it belongs to.
    func stored(_ record: ObservedProcess) throws(FlowValueRefusal) -> FlowProcess {
        try FlowProcess(record, personUserID: personUserID)
    }

    private func notKnown(
        _ reason: UnknownReason,
        process: FlowProcess?,
        joinFlags: JoinFlags
    ) throws(FlowValueRefusal) -> FlowAttribution {
        try FlowAttribution(
            process: process,
            actor: FlowActor(of: .notKnown(reason), sessionKind: nil),
            rootProgram: nil,
            strength: .none,
            chainComplete: nil,
            rootRunning: nil,
            joinFlags: joinFlags,
            tool: .notKnown(UnknownCode(reason))
        )
    }

    /// Whether the session's root was running: as the feed says, else as its record does.
    private func rootRunning(
        _ session: SessionRoot,
        _ records: [ObservedProcess],
        _ circumstances: Circumstances
    ) -> FlowFact<Bool> {
        if let known = circumstances.rootRunning {
            return known
        }
        return records.first { $0.key == session.process }.map { .known($0.exit == nil) } ?? .unknown(.notReported)
    }

    /// Which program made the connection: the subject's own, unless the subject is an agent's session and the process
    /// is one the session ran.
    private static func tool(_ attribution: Attribution, _ program: FlowProcess) -> FlowTool {
        switch attribution.actor {
        case let .session(root) where root.process != attribution.process:
            program.name.unknownCode.map { .notKnown($0) } ?? .namedByProcess
        case .session, .app, .system, .program:
            .subjectItself
        case let .notKnown(reason):
            .notKnown(UnknownCode(reason))
        }
    }

    /// A process nothing was read of but its key.
    private static func unread(_ key: ProcessKey) throws(FlowValueRefusal) -> FlowProcess {
        try FlowProcess(
            key: key,
            path: .unknown(.notReported),
            name: .unknown(.notReported),
            signing: .unknown(.notReported),
            parent: .unknown(.notReported),
            account: .unknown(.notReported)
        )
    }
}
