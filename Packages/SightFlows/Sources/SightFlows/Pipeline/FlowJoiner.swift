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

    /// Who a connection of `process` is attributed to. With no answer nothing is known of who made it. The flags
    /// `provisional` and `mayHaveLostSession` are the answer's to say.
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
            given.attribution,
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
