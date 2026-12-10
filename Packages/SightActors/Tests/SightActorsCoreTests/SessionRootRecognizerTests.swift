// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

@Suite("Recognizing an agent")
struct RecognizingAnAgentTests {
    @Test func `a program with an agent's name and path but another signature starts no session`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let lookAlike = tree.add(700, at: 20, parent: shell, .agentLookAlike)
        let child = tree.add(701, at: 21, parent: lookAlike, .curl)

        #expect(Fixture.resolve(lookAlike, in: tree).actor == Fixture.app("/Applications/Example Terminal.app"))
        #expect(Fixture.resolve(child, in: tree).actor == Fixture.app("/Applications/Example Terminal.app"))
    }

    @Test func `a match that claims a signature the process does not have is refused`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let lookAlike = tree.add(700, at: 20, parent: shell, .agentLookAlike)
        let resolver = LineageResolver(recognizer: CarelessRecognizer())
        var memory = AttributionMemory()

        let result = resolver.resolve(lookAlike, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.app("/Applications/Example Terminal.app"))
        #expect(memory.isEmpty)
    }

    @Test func `a match on the signature it claims is accepted from the same recognizer`() {
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        let resolver = LineageResolver(recognizer: CarelessRecognizer())
        var memory = AttributionMemory()

        let result = resolver.resolve(agent, in: tree.snapshot, memory: &memory)

        #expect(result.actor == Fixture.session(agent))
    }

    @Test func `match rules are the registry's two kinds, strongest first, and none of them is a name alone`() {
        // actors-and-agents §3: team and signing identifier together, then an exact folder and file name.
        // The registry (M2-05) has exactly these two kinds; the resolver does not lead it.
        #expect(MatchRule.allCases == [.codeSignature, .executablePath])
        #expect(MatchRule.codeSignature > MatchRule.executablePath)
    }

    /// A signature with every field given, to change one at a time.
    static func signing(
        validity: SignatureValidity = .anchoredToApple,
        adHoc: Bool = false,
        team: String? = "EXAMPLETM9"
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString("com.example.claimed"),
            teamIdentifier: team.map(ObservedString.init),
            isPlatformBinary: false,
            isAdHoc: adHoc,
            validity: validity
        )
    }

    static let path = Observed.known(ObservedString("/opt/example/bin/claimed"))

    @Test(arguments: [
        ("a valid signature by a team, anchored to Apple", Program(path: path, signing: .known(signing())), true),
        (
            "a signature that is not valid",
            Program(path: path, signing: .known(signing(validity: .invalid))),
            false
        ),
        (
            "a signature not checked",
            Program(path: path, signing: .known(signing(validity: .notChecked))),
            false
        ),
        (
            "a valid signature not shown to lead to Apple, as a self-made certificate gives",
            Program(path: path, signing: .known(signing(validity: .validWithoutAppleAnchor))),
            false
        ),
        ("an ad hoc signature", Program(path: path, signing: .known(signing(adHoc: true))), false),
        ("a signature with no team", Program(path: path, signing: .known(signing(team: nil))), false),
        ("a signature with an empty team", Program(path: path, signing: .known(signing(team: ""))), false),
        ("a signature not read", Program(path: path, signing: .unknown(.notReported)), false),
    ])
    func `a signature match is accepted only from a signature by a team, anchored to Apple`(
        _ case: String,
        program: Program,
        accepted: Bool
    ) {
        var tree = Tree()
        let key = tree.add(600, at: 40, parent: Tree.launchd, program)
        var memory = AttributionMemory()

        let result = LineageResolver(recognizer: ClaimingRecognizer(rule: .codeSignature))
            .resolve(key, in: tree.snapshot, memory: &memory)

        #expect((result.session != nil) == accepted, "\(`case`)")
    }

    @Test(arguments: [(path, true), (.unknown(.notReported), false)])
    func `a path match is accepted only when the path is known`(path: Observed<ObservedString>, accepted: Bool) {
        var tree = Tree()
        let key = tree.add(600, at: 40, parent: Tree.launchd, Program(path: path, signing: .unknown(.notReported)))
        var memory = AttributionMemory()

        let result = LineageResolver(recognizer: ClaimingRecognizer(rule: .executablePath))
            .resolve(key, in: tree.snapshot, memory: &memory)

        #expect((result.session != nil) == accepted)
    }
}

/// A recognizer that claims every process runs the example agent, by the rule it is given.
struct ClaimingRecognizer: SessionRootRecognizer {
    var rule: MatchRule

    func sessionRoot(_: ObservedProcess) -> AgentMatch? {
        AgentMatch(agent: FixtureRecognizer.exampleAgent, rule: rule)
    }
}
