// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

// Fixtures for what the person says a program is. The program asked about is `EngineProgram.helper`. Every program,
// team, signing identifier and registry entry here is made up.

typealias ToldEngine = SessionEngine<ToldRecognizer>

enum ToldFixture {
    /// The key of the entry a file has for the helper, when it has one.
    static let listed = AgentKey(rawValue: "listed-helper")

    /// What the helper is known by, and the key it gets when the person says it is an agent or a bot.
    static let helper = signature(of: .helper)
    static let told = AgentKey(toldFor: helper)

    static func signature(of program: EngineProgram) -> ProgramSignature {
        ProgramSignature(of: record(program))!
    }

    static func record(_ program: EngineProgram) -> ObservedProcess {
        PossibleAgentFixture.process(100, program)
    }

    /// What a registry file says of the helper.
    enum Listing: CaseIterable {
        case nothing
        case agent, bot
        /// An agent's own helper, which starts no session.
        case partOfAnAgent
        case app
        /// An agent, by where its file is and not by who signed it.
        case agentByPath
    }

    /// The engine's fixture file with an entry for the helper beside the others.
    static func matcher(_ listing: Listing, sequence: Int = 1) -> AgentMatcher {
        EngineRegistry.matcher(sequence: sequence, adding: entry(listing))
    }

    /// A file with an entry for the helper and no other. The engine's fixture file has an agent known by its place
    /// alone, which any program put there is taken for; this one has not.
    static func onlyMatcher(_ listing: Listing) -> AgentMatcher {
        let bytes = AgentsFile.file(sequence: 1, agents: entry(listing) ?? "")
        return AgentMatcher(try! AgentRegistry(decoding: bytes), digest: RegistryDigest.sha256(of: bytes)!)
    }

    /// The engine's fixture file with one more agent, which is two programs: the helper and the search tool.
    static func matcherOfTwo() -> AgentMatcher {
        matcher(.both)
    }

    /// Which of that agent's two programs a file knows it by: the helper, the first, or the search tool.
    enum Signed: CaseIterable {
        case neither, theFirst, theSecond, both
    }

    static func matcher(_ signed: Signed, sequence: Int = 1, agentPath: Bool = false) -> AgentMatcher {
        let helper = #"{"kind":"codeSignature","teamId":"EXAMPLETM9","signingId":"com.example.helper"}"#
        let search = #"{"kind":"codeSignature","teamId":"EXAMPLETM4","signingId":"com.example.search"}"#
        let rules: String? = switch signed {
        case .neither: nil
        case .theFirst: helper
        case .theSecond: search
        case .both: helper + "," + search
        }
        return EngineRegistry.matcher(
            sequence: sequence,
            agentPath: agentPath,
            adding: rules.map { entry("agent", startsSessions: true, $0) }
        )
    }

    static func entry(_ listing: Listing) -> String? {
        let signed = #"{"kind":"codeSignature","teamId":"EXAMPLETM9","signingId":"com.example.helper"}"#
        let placed = #"{"kind":"executablePath","directory":"/opt/example/bin","name":"example-helper"}"#
        return switch listing {
        case .nothing: nil
        case .agent: entry("agent", startsSessions: true, signed)
        case .bot: entry("bot", startsSessions: true, signed)
        case .partOfAnAgent: entry("agent", startsSessions: false, signed)
        case .app: entry("app", startsSessions: false, signed)
        case .agentByPath: entry("agent", startsSessions: true, placed)
        }
    }

    /// An entry for the helper: used in a terminal, with the narrowest preset.
    static func entry(_ kind: String, startsSessions: Bool, _ rules: String) -> String {
        #"{"key":"listed-helper","name":"Listed Helper","vendor":"Example Vendor","kind":"\#(kind)","# +
            #""surface":"cli","sessionRoot":\#(startsSessions),"match":[\#(rules)],"modelHosts":[],"# +
            #""defaultScope":"model-only"}"#
    }

    static func recognizer(
        _ listing: Listing = .nothing,
        sequence: Int = 1,
        said answer: PersonsAnswer?
    ) -> ToldRecognizer {
        ToldRecognizer(matcher(listing, sequence: sequence), answers: answer.map { [helper: $0] } ?? [:])
    }
}

extension ToldEngine {
    /// An engine over the fixture registry and these answers, with its opening already ended.
    static func fixture(
        _ recognizer: ToldRecognizer,
        limits: SessionEngineLimits = SessionEngineLimits(),
        opened: Bool = true
    ) -> ToldEngine {
        var engine = ToldEngine(
            recognizer: recognizer,
            began: EngineWorld.began,
            home: ProjectFixture.rule,
            startsAreExact: true,
            projectIDs: CountingProjectIDs(),
            limits: limits
        )
        if opened {
            engine.apply(.resynchronized)
        }
        return engine
    }
}
