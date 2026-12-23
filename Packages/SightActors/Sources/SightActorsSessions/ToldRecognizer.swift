// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Recognizes what the registry does and what the person said beside it (actors-and-agents §5): the registry says who
/// a program is, the person what it is.
///
/// - A program the person said nothing of is what the registry says.
/// - One they called just an app starts no session, whatever the registry says.
/// - One they called an agent or a bot starts a session of that kind: of the registry's agent, if the registry starts
///   one, and else under a key made from its signature (`AgentKey.init(toldFor:)`).
///
/// An answer is about a signature a program really runs with (`ProgramSignature`), asked of every process anew. So an
/// answer given about an interpreter counts for nothing once Sight's list has that interpreter. The answers are looked
/// up byte for byte; nothing observed becomes a pattern or a path.
public struct ToldRecognizer: SessionAgentRecognizer {
    /// The registry it reads.
    public let registry: AgentMatcher

    /// What the person said of each program.
    public let answers: [ProgramSignature: PersonsAnswer]

    /// The registry file, and those of the answers that change what it recognizes.
    public let fullIdentity: RecognizerIdentity

    /// The key each program the person called an agent or a bot has when the registry starts no session of it.
    private let toldKeys: [ProgramSignature: AgentKey]

    /// What the person said each told key's agent is, by the key's bytes.
    private let toldKinds: [[UInt8]: SessionKind]

    /// What the person said the registry's agents are, by the bytes of their keys.
    private let listedKinds: [[UInt8]: SessionKind]

    /// Makes a recognizer from a registry and what the person said, which may be nothing.
    public init(_ registry: AgentMatcher, answers: [ProgramSignature: PersonsAnswer]) {
        self.registry = registry
        self.answers = answers
        fullIdentity = RecognizerIdentity(registry: registry.identity, answers: answers.filter { signature, answer in
            answer != .app || registry.mayStartSession(from: signature)
        })
        var toldKeys: [ProgramSignature: AgentKey] = [:]
        var toldKinds: [[UInt8]: SessionKind] = [:]
        var said: [[UInt8]: Set<SessionKind>] = [:]
        for (signature, answer) in answers {
            guard let kind = answer.sessionKind else { continue }
            let key = AgentKey(toldFor: signature)
            toldKeys[signature] = key
            toldKinds[Self.bytes(of: key)] = kind
            if let entry = registry.entry(signedBy: signature), entry.isSessionRoot {
                said[Self.bytes(of: entry.key), default: []].insert(kind)
            }
        }
        self.toldKeys = toldKeys
        self.toldKinds = toldKinds
        // One agent has one kind. Where the person said both of programs the registry has as one agent, the registry's
        // kind stands.
        listedKinds = said.compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    /// The registry file alone. What tells one recognizer from another is `fullIdentity`.
    public var identity: RegistryIdentity {
        registry.identity
    }

    /// What the person said of the program a process runs, or `nil` if they said nothing, or it has no signature an
    /// answer could be kept by.
    public func answer(about process: ObservedProcess) -> PersonsAnswer? {
        guard !answers.isEmpty else { return nil }
        return ProgramSignature(of: process).flatMap { answers[$0] }
    }

    /// The agent this process starts a session of, by the registry and what the person said of its program.
    public func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        guard !answers.isEmpty, let signature = ProgramSignature(of: process), let answer = answers[signature] else {
            return registry.sessionRoot(process)
        }
        guard answer != .app else { return nil }
        return registry.sessionRoot(process)
            ?? toldKeys[signature].map { AgentMatch(agent: $0, rule: .codeSignature) }
    }

    /// What is known of an agent: of one only the person told about, its kind alone; of the registry's, what the file
    /// says, with the kind the person gave it.
    public func facts(of agent: AgentKey) -> SessionAgentFacts? {
        let key = Self.bytes(of: agent)
        if let kind = toldKinds[key] {
            return SessionAgentFacts(kind: kind, surface: nil, defaultScope: nil)
        }
        guard let facts = registry.facts(of: agent) else { return nil }
        guard let kind = listedKinds[key] else { return facts }
        return SessionAgentFacts(kind: kind, surface: facts.surface, defaultScope: facts.defaultScope)
    }

    /// A key's bytes: two keys are one only byte for byte.
    private static func bytes(of key: AgentKey) -> [UInt8] {
        Array(key.rawValue.utf8)
    }
}
