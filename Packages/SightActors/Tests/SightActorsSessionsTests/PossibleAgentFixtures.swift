// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

// Fixtures for the rule for possible agents. Every program, path, team, signing identifier and provider here is made
// up; generic tools keep their usual names only. Nothing was observed on a real machine.

/// Programs the rule's tests run.
extension EngineProgram {
    /// A command-line program no registry knows.
    static let helper = signed("/opt/example/bin/example-helper", "com.example.helper", team: "EXAMPLETM9")
    static let git = signed("/opt/example/bin/git", "com.example.git", team: "EXAMPLETM4")
    static let search = signed("/opt/example/bin/example-search", "com.example.search", team: "EXAMPLETM4")
    static let build = signed("/opt/example/bin/example-build", "com.example.build", team: "EXAMPLETM4")
    /// An interpreter installed as a framework: its program is in an app bundle of its own.
    static let python = signed(
        "/opt/example/Python.app/Contents/MacOS/Python",
        "com.example.python",
        team: "EXAMPLETM4"
    )

    static let chat = signed(
        "/Applications/Example Chat.app/Contents/MacOS/Example Chat",
        "com.example.chat",
        team: "EXAMPLETM8"
    )
    /// One of the chat app's own helpers, by its name.
    static func chatHelper(_ name: String) -> EngineProgram {
        signed(
            "/Applications/Example Chat.app/Contents/Frameworks/\(name).app/Contents/MacOS/\(name)",
            "com.example.chat.helper", team: "EXAMPLETM8"
        )
    }

    /// Another program in the chat app's bundle, such as an interpreter it ships.
    static func inChat(_ name: String) -> EngineProgram {
        signed(
            "/Applications/Example Chat.app/Contents/Resources/bin/\(name)", "com.example.chat.\(name)",
            team: "EXAMPLETM8"
        )
    }

    /// The same signature on a program at another path.
    func at(_ path: String) -> EngineProgram {
        EngineProgram(path: .known(ObservedString(path)), signing: signing)
    }

    /// The same program with another signature.
    func with(_ change: (inout SigningIdentity) -> Void) -> EngineProgram {
        guard case var .known(identity) = signing else { return self }
        change(&identity)
        return EngineProgram(path: path, signing: .known(identity))
    }
}

/// Activities of one candidate, pid 100, built around a case the rule proposes: one contact at second 0 and three
/// tools at seconds 10, 20 and 30. A test changes one thing. Times are seconds after `SessionFixture.start`.
enum PossibleAgentFixture {
    static let candidate: Int32 = 100
    static let provider = ModelProviderKey(rawValue: "example-model-service")

    /// A process, by default a child of the candidate and still running.
    static func process(
        _ pid: Int32,
        _ program: EngineProgram,
        parent: Int32? = candidate,
        at second: Double = 0,
        endedAt end: Double? = nil
    ) -> ObservedProcess {
        ObservedProcess(
            key: SessionFixture.key(pid),
            source: .demo,
            parent: parent.map { .known(SessionFixture.key($0)) } ?? .unknown(.notReported),
            ownerUserID: .known(501),
            executablePath: program.path,
            name: .unknown(.notReported),
            signing: program.signing,
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: SessionFixture.at(second),
            lastSeen: SessionFixture.at(end ?? second),
            exit: end.map { ProcessExit(time: SessionFixture.at($0), isExact: true) }
        )
    }

    static func contact(
        of pid: Int32 = candidate,
        _ key: ModelProviderKey = provider,
        _ basis: ModelProviderContact.Basis = .boundName,
        from: Double = 0,
        to: Double? = nil
    ) -> ModelProviderContact {
        ModelProviderContact(
            process: SessionFixture.key(pid),
            provider: key,
            basis: basis,
            firstSeen: SessionFixture.at(from),
            lastSeen: SessionFixture.at(to ?? from)
        )
    }

    /// Three different tools, first seen at these seconds.
    static func tools(_ first: Double = 10, _ second: Double = 20, _ third: Double = 30) -> [ObservedProcess] {
        [
            process(201, .git, at: first), process(202, .search, at: second), process(203, .build, at: third),
        ]
    }

    /// An answer of no session for the candidate, as the seam gives it.
    static func answer(
        of pid: Int32 = candidate,
        _ actor: AttributedActor = .app(bundlePath: ObservedString("/Applications/Example Terminal.app")),
        walkEnd: WalkEnd = .launchd,
        mayHaveLostSession: Bool = false
    ) -> SessionAttribution {
        .answered(ProcessAnswer(
            attribution: Attribution(
                process: SessionFixture.key(pid),
                actor: actor,
                enclosing: nil,
                link: .ancestor(depth: 2),
                walkEnd: walkEnd,
                responsibility: .notReported(.notCovered)
            ),
            mayHaveLostSession: mayHaveLostSession,
            rootProgram: nil
        ))
    }

    static func activity(
        _ program: EngineProgram = .helper,
        below: [ObservedProcess] = tools(),
        contacts: [ModelProviderContact] = [contact()],
        since: Double = 0
    ) -> ProgramActivity {
        ProgramActivity(
            candidate: process(candidate, program, parent: 1),
            below: below,
            inAgentsSessions: .known([]),
            attribution: answer(),
            runsProgramSince: SessionFixture.at(since),
            isAnotherPersons: .known(false),
            browser: .known(.notABrowser),
            isInRegistry: .known(false),
            personsAnswer: .known(nil),
            contacts: .known(contacts)
        )
    }

    /// The proposal a finding makes, if it makes one.
    static func proposal(_ activity: ProgramActivity) -> PossibleAgentProposal? {
        if case let .possibleAgent(proposal) = PossibleAgentRule.finding(for: activity) {
            return proposal
        }
        return nil
    }
}
