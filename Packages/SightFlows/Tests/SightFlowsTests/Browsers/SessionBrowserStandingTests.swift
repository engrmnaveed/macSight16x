// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// Which sessions are a browser's, by the program each was recognized by, and what that says of their connections.
struct SessionBrowserStandingTests {
    /// The two kinds of agent the list is asked about differently.
    enum Agent: Sendable {
        case registry, told

        var key: AgentKey {
            switch self {
            case .registry: Fixture.agentKey
            case .told: MadeSession.toldKey
            }
        }
    }

    /// One root's program and what the list says of its session, for an agent of the registry and for a told one.
    struct Case: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let path: FlowFact<ObservedString>
        let signing: FlowFact<SigningIdentity>
        let registry: SessionBrowserStanding
        let told: SessionBrowserStanding

        /// `told` is what is said of a told agent where that is another thing.
        init(
            _ name: String,
            _ path: FlowFact<ObservedString>,
            _ signing: FlowFact<SigningIdentity>,
            _ registry: SessionBrowserStanding,
            told: SessionBrowserStanding? = nil
        ) {
            testDescription = name
            self.path = path
            self.signing = signing
            self.registry = registry
            self.told = told ?? registry
        }
    }

    /// An app the person added, the default browser, an app inside that one that they added too, a program with a team,
    /// and a part of macOS. And the signatures of a default browser and of an added app, wherever those are.
    static let list = BrowserList(
        defaultBrowser: ObservedString("/Applications/Example Default.app"),
        bundlePaths: ["/Applications/Example Browser.app", "/Applications/Example Default.app/Contents/Inner.app"]
            .map { ObservedString($0) },
        signatures: MadeProcess.browsers.signatures.union([
            BrowserSignature(teamIdentifier: nil, signingIdentifier: "com.example.web-part", programName: "web-part"),
        ]),
        personsSignatures: .init(ofDefault: [persons("com.example.default")], ofAdded: [persons("com.example.added")])
    )

    private static func persons(_ identifier: String) -> BrowserSignature {
        BrowserSignature(teamIdentifier: "EXAMPLETM1", signingIdentifier: identifier, programName: "Example Web")
    }

    private static func moved(_ identifier: String) -> FlowFact<SigningIdentity> {
        .known(MadeProcess.signature(identifier, team: "EXAMPLETM1"))
    }

    private static let bundled = known("/Applications/Example Browser.app/Contents/MacOS/Example")
    private static let elsewhere = known("/opt/example/bin/example-agent")
    private static let gone = FlowFact<ObservedString>.unknown(.notKept)
    private static let honest = FlowFact.known(MadeProcess.signature("com.example.agent", team: "EXAMPLETEAM"))
    private static let listed = FlowFact.known(MadeProcess.signature("com.example.web-helper", team: "EXAMPLEWEB"))
    private static let notCovered = FlowFact<SigningIdentity>.unknown(.notCovered)
    private static let notReported = FlowFact<SigningIdentity>.unknown(.notReported)

    private static func known(_ path: String) -> FlowFact<ObservedString> {
        .known(ObservedString(path))
    }

    static let cases: [Case] = [
        Case("a program on no list", elsewhere, honest, .notABrowser),
        Case("one with a listed signature", elsewhere, listed, .listedBySignature),
        Case(
            "one with the signature of a listed part of macOS",
            elsewhere,
            .known(MadeProcess.signature("com.example.web-part", team: nil, isPlatformBinary: true)),
            .listedBySignature
        ),
        Case(
            "one that says a listed identifier and signed itself",
            elsewhere,
            .known(MadeProcess.signature("com.example.web-helper", team: "EXAMPLEWEB", isAdHoc: true)),
            .notABrowser
        ),
        Case(
            "one whose listed signature was not checked",
            elsewhere,
            .known(MadeProcess.signature("com.example.web-helper", team: "EXAMPLEWEB", validity: .notChecked)),
            .listedBySignature
        ),
        Case("one inside an app the person added", bundled, honest, .notABrowser, told: .inAddedApp),
        Case(
            "one inside the default browser",
            known("/Applications/Example Default.app/Contents/MacOS/Example"), honest,
            .notABrowser, told: .inDefaultBrowser
        ),
        Case(
            "one inside both",
            known("/Applications/Example Default.app/Contents/Inner.app/Contents/MacOS/Inner"), honest,
            .notABrowser, told: .inDefaultBrowser
        ),
        Case("one inside it with a listed signature", bundled, listed, .listedBySignature),
        // The person's own browsers wherever they are. An agent of the registry is a browser's by Sight's list alone.
        Case(
            "the default browser at another place", elsewhere, moved("com.example.default"),
            .notABrowser, told: .inDefaultBrowser
        ),
        Case(
            "an app the person added, at another place", elsewhere, moved("com.example.added"),
            .notABrowser, told: .inAddedApp
        ),
        Case(
            "one with no path and the signature of such an app", .unknown(.notReported), moved("com.example.added"),
            .notABrowser, told: .inAddedApp
        ),
        Case(
            "one whose signature cannot be read, with the file name of such an app",
            known("/opt/copy/Example Web"), notCovered, .notABrowser, told: .mayBeABrowser
        ),
        Case(
            "one beside such an app, whose name begins alike",
            known("/Applications/Example Browser.app2/agent"), honest, .notABrowser
        ),
        // A path that is missing never comes, and a registry's agent does not need one.
        Case("one with no path", .unknown(.notReported), honest, .notABrowser, told: .mayBeABrowser),
        Case("one with no path and a listed signature", .unknown(.notCovered), listed, .listedBySignature),
        Case(
            "one whose path was cut",
            known(String(repeating: "/abcdefg", count: 2000)), honest, .notABrowser, told: .mayBeABrowser
        ),
        Case(
            "one whose path was cut inside an app the person added",
            known("/Applications/Example Browser.app" + String(repeating: "/abcdefg", count: 2000)), honest,
            .notABrowser, told: .inAddedApp
        ),
        // A signature that is still to come is waited for, whatever the file is called.
        Case("one whose signature is still to come", elsewhere, notReported, .mayBeABrowser),
        Case(
            "one inside such an app whose signature is still to come",
            bundled, notReported, .mayBeABrowser, told: .inAddedApp
        ),
        // One that never comes leaves the name of the file, as for any program.
        Case("one whose signature cannot be read", elsewhere, notCovered, .notABrowser),
        Case(
            "one whose signature cannot be read, with a listed program's name",
            known("/opt/copy/web-helper"), notCovered, .mayBeABrowser
        ),
        Case("one whose signature cannot be read, its path cut", known(
            String(repeating: "/abcdefg", count: 2000)
        ), notCovered, .mayBeABrowser),
        Case("one of which nothing is known", .unknown(.notReported), notReported, .rootNotKnown),
        Case("one of which nothing can be known", .unknown(.notCovered), notCovered, .rootNotKnown),
        // Where the store let go of the path. What the signature alone says stands.
        Case("one whose path went by its age", gone, honest, .notABrowser, told: .pathGoneByAge),
        Case("one whose path went by its age, with a listed signature", gone, listed, .listedBySignature),
        Case("one whose path went by its age and whose signature never came", gone, notReported, .pathGoneByAge),
        Case("one whose path went by its age and whose signature cannot be read", gone, notCovered, .pathGoneByAge),
    ]

    private static func program(_ test: Case, _ agent: Agent, _ rule: MatchRule) -> FlowRootProgram {
        let root = SessionRoot(process: Fixture.rootKey, agent: agent.key, rule: rule)
        return FlowRootProgram(session: root, path: test.path, signing: test.signing)
    }

    /// The kind of rule that recognized it changes nothing: an agent found by its path can turn out to have a listed
    /// browser's signature, and is then a browser's.
    @Test(arguments: cases, MatchRule.allCases)
    func `what the list says of a session`(test: Case, rule: MatchRule) {
        #expect(Self.list.standing(of: Self.program(test, .registry, rule)) == test.registry)
        #expect(Self.list.standing(of: Self.program(test, .told, rule)) == test.told)
    }

    /// The program that connects is not asked about: a browser an agent starts is the agent's, and a tool a browser's
    /// session starts is the browser's. Where a row went is forgotten only where the list says that it is one's: the
    /// store may still have it where it only may be, and would then refuse its later records.
    @Test(arguments: cases, [Agent.registry, .told])
    func `a session's connections are its root's, whatever program makes them`(test: Case, agent: Agent) throws {
        let program = Self.program(test, agent, .codeSignature)
        let standing = agent == .told ? test.told : test.registry
        let expected: BrowserDecision = switch standing {
        case .listedBySignature, .inDefaultBrowser, .inAddedApp: .browser
        case .notABrowser: .kept(.session)
        case .mayBeABrowser, .pathGoneByAge: .mayBeBrowser
        case .rootNotKnown: .rootNotKnown
        }
        let programs: [(FlowFact<ObservedString>, FlowFact<SigningIdentity>)] = [
            (Self.known("/usr/bin/curl"), Self.honest), (Self.bundled, Self.listed),
            (.unknown(.notReported), .unknown(.notReported)),
        ]
        for (path, signing) in programs {
            let attribution = try Self.attribution(of: program, path: path, signing: signing)
            #expect(BrowserRule.decision(for: BrowserEvidence(attribution), in: Self.list) == expected)
            #expect(FlowOwner(attribution).isBrowsers(by: Self.list) == standing.isBrowser)
            // What is stored of it is told but where the list says or may say that it is a browser's.
            let isTold = standing == .notABrowser || standing == .pathGoneByAge
            #expect(Self.list.clearsFarEnd(of: attribution) == !isTold)
            // On screen what a session does is the agent's, though its far ends are not kept.
            #expect(!Self.list.isKnownBrowser(attribution))
        }
    }

    private static func attribution(
        of program: FlowRootProgram,
        path: FlowFact<ObservedString>,
        signing: FlowFact<SigningIdentity>
    ) throws -> FlowAttribution {
        try FlowAttribution(
            process: FlowProcess(
                key: Fixture.processKey,
                path: path,
                name: .unknown(.notReported),
                signing: signing,
                parent: .unknown(.notReported),
                account: .unknown(.notReported)
            ),
            actor: FlowActor(of: .session(program.session), sessionKind: .agent),
            rootProgram: program,
            strength: .observed,
            chainComplete: true,
            rootRunning: .known(true),
            joinFlags: [],
            tool: .subjectItself
        )
    }

    @Test func `an empty list has no session but may be told of one whose signature is still to come`() {
        let empty = BrowserList(bundlePaths: [], signatures: [])
        for test in Self.cases where test.path.isKnown && test.signing != Self.notReported {
            for agent in [Agent.registry, .told] {
                let isCut = agent == .told && test.path.value?.isTruncated == true
                #expect(
                    empty.standing(of: Self.program(test, agent, .codeSignature))
                        == (isCut ? .mayBeABrowser : .notABrowser)
                )
            }
        }
    }

    /// What the store and the screens ask of it.
    @Test func `one is a browser's only where the list says so, and is kept only where it says not`() {
        let browsers = SessionBrowserStanding.allCases.filter(\.isBrowser)
        let kept = SessionBrowserStanding.allCases.filter(\.keepsFarEnds)
        let cleared = SessionBrowserStanding.allCases.filter(\.clearsFarEnds)
        #expect(browsers == [.listedBySignature, .inDefaultBrowser, .inAddedApp])
        #expect(kept == [.notABrowser])
        #expect(cleared == [.listedBySignature, .inDefaultBrowser, .inAddedApp, .mayBeABrowser, .rootNotKnown])
    }

    @Test func `a root that is not known keeps nothing and settles nothing`() {
        #expect(!BrowserDecision.rootNotKnown.isKept)
        #expect(!BrowserDecision.rootNotKnown.isSettled)
    }
}
