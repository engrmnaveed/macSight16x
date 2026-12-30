// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// Whether what the lists say of the program one word gives a session goes for the program of another word too. The
/// store keeps the far end of a connection only where its session's row covers the connection's own answer.
struct RootProgramCoverTests {
    typealias Agent = SessionBrowserStandingTests.Agent

    private static let path = FlowFact.known(ObservedString("/opt/example/bin/example-agent"))
    private static let otherPath = FlowFact.known(ObservedString("/Applications/Example Browser.app/Contents/agent"))
    private static let noPath = FlowFact<ObservedString>.unknown(.notReported)
    private static let gone = FlowFact<ObservedString>.unknown(.notKept)

    private static let honest = signed()
    private static let listed = signed("com.example.web-helper", team: "EXAMPLEWEB")
    private static let noSigning = FlowFact<SigningIdentity>.unknown(.notReported)

    private static func signed(
        _ identifier: String = "com.example.agent",
        team: String? = "EXAMPLETEAM",
        validity: SignatureValidity = .anchoredToApple,
        isPlatformBinary: Bool = false,
        isAdHoc: Bool = false
    ) -> FlowFact<SigningIdentity> {
        .known(MadeProcess.signature(
            identifier, team: team, validity: validity, isPlatformBinary: isPlatformBinary, isAdHoc: isAdHoc
        ))
    }

    private static func program(
        _ path: FlowFact<ObservedString>,
        _ signing: FlowFact<SigningIdentity>,
        _ agent: Agent = .told
    ) -> FlowRootProgram {
        let root = SessionRoot(process: Fixture.rootKey, agent: agent.key, rule: .codeSignature)
        return FlowRootProgram(session: root, path: path, signing: signing)
    }

    /// Two words about one session, and whether the first covers the second, for a told agent and for the registry's.
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let own: (FlowFact<ObservedString>, FlowFact<SigningIdentity>)
        let other: (FlowFact<ObservedString>, FlowFact<SigningIdentity>)
        let told: Bool
        let registry: Bool

        init(
            _ name: String,
            _ own: (FlowFact<ObservedString>, FlowFact<SigningIdentity>),
            _ other: (FlowFact<ObservedString>, FlowFact<SigningIdentity>),
            _ told: Bool,
            registry: Bool? = nil
        ) {
            testDescription = name
            self.own = own
            self.other = other
            self.told = told
            self.registry = registry ?? told
        }
    }

    static let cases = [
        Case("the same", (path, honest), (path, honest), true),
        Case("one that knows no signature", (path, honest), (path, noSigning), true),
        Case("one that knows no path", (path, honest), (noPath, honest), true),
        Case("one that knows nothing", (path, honest), (noPath, noSigning), true),
        Case("nothing known of either", (noPath, noSigning), (noPath, noSigning), true),
        Case("one that knows the signature first", (path, noSigning), (path, honest), false),
        Case("one that knows the path first", (noPath, honest), (path, honest), false, registry: true),
        Case("one whose path the row let go of", (gone, honest), (path, honest), false, registry: true),
        Case("another copy", (path, honest), (otherPath, honest), false, registry: true),
        Case("another copy, its signature still to come", (path, honest), (otherPath, noSigning), false),
        Case("another signer at the same path", (path, honest), (path, listed), false),
        Case("another identifier", (path, honest), (path, signed("com.example.other")), false),
        Case("no team", (path, honest), (path, signed(team: nil)), false),
        Case("a part of macOS", (path, honest), (path, signed(isPlatformBinary: true)), false),
        Case("one that nobody signed", (path, .known(.ofNobody)), (path, .known(.ofNobody)), true),
        Case("one that nobody signed, for one that was not read", (path, noSigning), (path, .known(.ofNobody)), false),
        Case("one that nobody signed, for a signed one", (path, honest), (path, .known(.ofNobody)), false),
        // The file on disk may be replaced while the program runs, and its signature is then no longer valid.
        Case("one no longer valid", (path, honest), (path, signed(validity: .invalid)), true),
        Case("one not checked", (path, honest), (path, signed(validity: .notChecked)), true),
        Case("one shown not to be Apple's", (path, honest), (path, signed(validity: .validWithoutAppleAnchor)), false),
        Case(
            "two that anyone can have written",
            (path, signed(isAdHoc: true)), (path, signed("other", validity: .validWithoutAppleAnchor)), true
        ),
        Case(
            "a path that only looks the same",
            (.known(ObservedString("/opt/caf\u{E9}")), honest), (.known(ObservedString("/opt/cafe\u{301}")), honest),
            false, registry: true
        ),
        Case(
            "an identifier that only looks the same",
            (path, signed("caf\u{E9}")), (path, signed("cafe\u{301}")), false
        ),
        // Every list says the same of two that were cut alike, and may say another thing of one that was not cut.
        Case("a path that was cut alike", (long("a"), honest), (long("b"), honest), true),
        Case("a path of which the row has all", (long(""), honest), (long("b"), honest), false, registry: true),
    ]

    /// A path as long as one may be, and what comes after it, which is cut.
    private static func long(_ rest: String) -> FlowFact<ObservedString> {
        .known(ObservedString(String(repeating: "/abcdefg", count: ObservedString.byteLimit / 8) + rest))
    }

    @Test(arguments: cases)
    func `one word covers another that knows no more, of the same program`(test: Case) {
        for (agent, covers) in [(Agent.told, test.told), (.registry, test.registry)] {
            let own = Self.program(test.own.0, test.own.1, agent)
            let other = Self.program(test.other.0, test.other.1, agent)
            #expect(own.covers(other) == covers, "\(agent)")
        }
        // Outside sessions a list is asked about the path too, as for an agent the person added.
        let own = FlowProgram(path: test.own.0, signing: test.own.1)
        #expect(own.covers(FlowProgram(path: test.other.0, signing: test.other.1)) == test.told, "a process")
    }

    @Test func `no word covers one about another session`() {
        let own = Self.program(Self.path, Self.honest)
        #expect(!own.covers(Self.program(Self.path, Self.honest, .registry)))
        #expect(!own.covers(.notKnown(MadeSession.root(9))))
    }

    /// What it is for: a list that comes to name the program of the answer names that of the row, so what was kept by
    /// the row is found by the row again.
    @Test func `whatever list names the other program names the one that covers it`() {
        var covered = 0
        for agent in [Agent.told, .registry] {
            let programs = Self.words.map { Self.program($0.path, $0.signing, agent) }
            for own in programs {
                for other in programs where own.covers(other) {
                    covered += 1
                    for list in Self.lists where list.standing(of: other).isBrowser {
                        #expect(list.standing(of: own).isBrowser, "\(agent)")
                    }
                }
            }
        }
        #expect(covered > 100)
    }

    /// The same of a process's program, by the rule for a connection outside any session.
    @Test func `whatever list names a process's other program names the one that covers it`() {
        func isBrowsers(_ program: FlowProgram, by list: BrowserList) -> Bool {
            BrowserRule.decision(for: program, of: nil, in: list) == .browser
        }
        var named = 0
        for own in Self.words {
            for other in Self.words where own.covers(other) {
                for list in Self.lists where isBrowsers(other, by: list) {
                    named += 1
                    #expect(isBrowsers(own, by: list))
                }
            }
        }
        #expect(named > 100)
    }

    /// What can be said of a program, each path with each signature.
    private static let words: [FlowProgram] = {
        let signatures = [
            honest, listed, noSigning, .unknown(.notCovered), signed(validity: .invalid), signed(isAdHoc: true),
            signed("com.example.part", team: nil, isPlatformBinary: true),
            signed("com.example.web-helper", team: "EXAMPLEWEB", validity: .validWithoutAppleAnchor),
        ]
        return [path, otherPath, noPath, gone].flatMap { path in
            signatures.map { FlowProgram(path: path, signing: $0) }
        }
    }()

    /// Two signatures that count as one signer's get one answer from every list, one that knows who signs there
    /// included.
    @Test func `no list tells two signatures of one signer apart`() {
        let signatures = Set(Self.words.compactMap(\.signing.value))
        var same = 0
        for one in signatures {
            for other in signatures where BrowserRule.isSameSigner(one, other) {
                same += 1
                for list in Self.lists {
                    let programs = [one, other].map { FlowProgram(path: Self.otherPath, signing: .known($0)) }
                    let isBrowsers = programs.map { BrowserRule.decision(for: $0, of: nil, in: list) == .browser }
                    #expect(isBrowsers[0] == isBrowsers[1])
                }
            }
        }
        #expect(same > signatures.count)
    }

    /// Every list that can be made of what the programs of those tests say, by who signs at its places too.
    private static let lists = [BrowserSigner.notKnown, .team("EXAMPLETEAM"), .team("EXAMPLEWEB"), .macOS]
        .flatMap(every)

    private static func every(signedBy signer: BrowserSigner) -> [BrowserList] {
        let bundles = ["/Applications/Example Browser.app", "/opt/example"].map { ObservedString($0) }
        let signatures = [
            BrowserSignature(
                teamIdentifier: "EXAMPLETEAM", signingIdentifier: "com.example.agent", programName: "example-agent"
            ),
            BrowserSignature(
                teamIdentifier: "EXAMPLEWEB", signingIdentifier: "com.example.web-helper", programName: "web-helper"
            ),
            BrowserSignature(teamIdentifier: nil, signingIdentifier: "com.example.part", programName: "part"),
        ]
        return (0 ..< 32).map { mask in
            BrowserList(
                bundlePaths: bundles.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element),
                signer: signer,
                signatures: Set(signatures.enumerated().filter { mask & (4 << $0.offset) != 0 }.map(\.element))
            )
        }
    }
}
