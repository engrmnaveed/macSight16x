// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
import Testing

/// Whose far ends are stored (`../decisions.md` #98), one line of the rule at a time. Nobody knows who signs at the
/// place on the list here; where somebody does is `BrowserPlaceRuleTests`'.
struct BrowserRuleTests {
    /// One program and what the rule says of it.
    struct Case: CustomTestStringConvertible, Sendable {
        let testDescription: String
        var actor: AttributedActor = .program(path: ObservedString("/opt/example/bin/tool"))
        var path: FlowFact<ObservedString> = .known(ObservedString("/opt/example/bin/tool"))
        var signing: FlowFact<SigningIdentity> = .known(MadeProcess.signature("com.example.tool", team: "EXAMPLETEAM"))
        let expected: BrowserDecision
    }

    private static let browser = "/Applications/Example Browser.app"
    /// Where the program of a bundle is, below it.
    private static let inside = "/Contents/MacOS/Example"
    private static let helper = "/Library/Example/web-helper"
    private static let helperSignature = MadeProcess.signature("com.example.web-helper", team: "EXAMPLEWEB")

    private static func app(_ path: String) -> AttributedActor {
        .app(bundlePath: ObservedString(path))
    }

    private static func known(_ path: String) -> FlowFact<ObservedString> {
        .known(ObservedString(path))
    }

    private static func signed(
        _ validity: SignatureValidity,
        team: String? = "EXAMPLEWEB",
        isPlatformBinary: Bool = false,
        isAdHoc: Bool = false
    ) -> FlowFact<SigningIdentity> {
        .known(MadeProcess.signature(
            "com.example.web-helper",
            team: team,
            validity: validity,
            isPlatformBinary: isPlatformBinary,
            isAdHoc: isAdHoc
        ))
    }

    static let cases: [Case] = [
        Case("a program with a verified signature of its own", expected: .kept(.signature)),
        Case(
            "a program whose signature was not checked",
            signing: .known(MadeProcess.signature("com.example.tool", team: "EXAMPLETEAM", validity: .notChecked)),
            expected: .kept(.path)
        ),
        Case(
            "a program whose signature is missing, under a name no listed browser has",
            signing: .unknown(.notReported), expected: .kept(.path)
        ),
        Case("the listed bundle", actor: app(browser), path: known(browser + inside), expected: .browser),
        Case(
            "a helper inside the listed bundle, whose actor is the program",
            actor: .program(path: ObservedString(browser + inside)), path: known(browser + inside), expected: .browser
        ),
        Case("a browser under macOS, by its path", actor: .system, path: known(browser + inside), expected: .browser),
        Case(
            "the listed bundle, its program's path not known",
            actor: app(browser), path: .unknown(.notReported), expected: .browser
        ),
        Case("a program elsewhere, whose actor is the listed bundle", actor: app(browser), expected: .browser),
        Case(
            "a bundle whose name begins like the listed one's",
            actor: app(browser + "2"), path: known(browser + "2" + inside), expected: .kept(.signature)
        ),
        Case(
            "the listed program, by its verified signature",
            actor: .system, path: known(helper), signing: signed(.anchoredToApple), expected: .browser
        ),
        Case(
            "the listed signature, not checked",
            path: known("/opt/x"), signing: signed(.notChecked), expected: .browser
        ),
        Case(
            "the listed signature, no longer matching the file",
            path: known("/opt/x"), signing: signed(.invalid), expected: .browser
        ),
        Case(
            "the listed identifiers, signed by no one Apple knows",
            path: known("/opt/x"), signing: signed(.validWithoutAppleAnchor), expected: .kept(.path)
        ),
        Case(
            "the listed identifiers, ad hoc",
            path: known("/opt/x"), signing: signed(.notChecked, isAdHoc: true), expected: .kept(.path)
        ),
        Case(
            "the listed identifier under another team",
            path: known("/opt/x"), signing: signed(.anchoredToApple, team: "EXAMPLETEAM"), expected: .kept(.signature)
        ),
        Case(
            "the listed identifier with no team",
            path: known("/opt/x"), signing: signed(.anchoredToApple, team: nil), expected: .kept(.signature)
        ),
        Case(
            "a program with the listed file name and no signature yet",
            path: known("/opt/copy/web-helper"), signing: .unknown(.notReported), expected: .mayBeBrowser
        ),
        Case(
            "a program whose path was cut and that has no signature yet",
            path: known(String(repeating: "/abcdefg", count: 2000)), signing: .unknown(.notReported),
            expected: .mayBeBrowser
        ),
        Case("a program whose path is not known", path: .unknown(.notReported), expected: .mayBeBrowser),
        Case("nobody known", actor: .notKnown(.notReported), expected: .actorNotKnown),
        Case(
            "the browser inside an agent's session",
            actor: .session(Fixture.root), path: known(browser + inside), expected: .kept(.session)
        ),
        Case(
            "a program of a session of which nothing is read",
            actor: .session(Fixture.root), path: .unknown(.notReported), signing: .unknown(.notReported),
            expected: .kept(.session)
        ),
    ]

    private static func decision(
        _ test: Case,
        in list: BrowserList = MadeProcess.browsers,
        _ joinFlags: JoinFlags = []
    ) throws -> BrowserDecision {
        try BrowserRule.decision(for: BrowserEvidence(attribution(test, joinFlags)), in: list)
    }

    private static func attribution(_ test: Case, _ joinFlags: JoinFlags = []) throws -> FlowAttribution {
        let isInSession = test.actor == .session(Fixture.root)
        let actor = FlowActor(of: test.actor, sessionKind: nil)
        return try FlowAttribution(
            process: FlowProcess(
                key: Fixture.processKey,
                path: test.path,
                name: .unknown(.notReported),
                signing: test.signing,
                parent: .unknown(.notReported),
                account: .unknown(.notReported)
            ),
            actor: actor,
            rootProgram: isInSession ? Fixture.rootProgram : nil,
            strength: actor.key.kind == .notKnown ? .none : .observed,
            chainComplete: isInSession ? true : nil,
            rootRunning: isInSession ? .known(true) : nil,
            joinFlags: joinFlags,
            tool: .subjectItself
        )
    }

    @Test(arguments: cases) func `the rule`(test: Case) throws {
        #expect(try Self.decision(test) == test.expected)
    }

    /// Who reads a stored connection back is told of a browser only where the rule says so and the actor is the
    /// browser. What connects for macOS, for a program elsewhere or for an app that shows a web view is not that actor.
    @Test(arguments: cases + webViews) func `a stored connection is called a browser's only where the browser made it`(
        test: Case
    ) throws {
        let isKnown = try MadeProcess.browsers.isKnownBrowser(Self.attribution(test))
        #expect(isKnown == Self.browsersThemselves.contains(test.testDescription))
        #expect(try !isKnown || Self.decision(test) == .browser)
    }

    /// What the rule would not store today is not told of either, whoever it is told for, and a doubt that is only of
    /// one answer takes nothing back.
    @Test(arguments: cases + webViews) func `a stored connection's place is cleared where a browser may have made it`(
        test: Case
    ) throws {
        let isCleared = test.expected == .browser || test.expected == .mayBeBrowser
        #expect(try MadeProcess.browsers.clearsFarEnd(of: Self.attribution(test)) == isCleared)
        guard test.expected != .kept(.session) else { return }
        #expect(try MadeProcess.browsers.clearsFarEnd(of: Self.attribution(test, .mayHaveLostSession)) == isCleared)
    }

    private static let browsersThemselves: Set = [
        "the listed bundle", "a helper inside the listed bundle, whose actor is the program",
        "the listed bundle, its program's path not known", "a program elsewhere, whose actor is the listed bundle",
        "a program with the listed signature", "an app whose own program has the listed signature",
    ]

    /// The listed program connects by itself, inside an app, and for one.
    private static let webViews: [Case] = [
        Case(
            "a program with the listed signature", actor: .program(path: ObservedString(helper)),
            path: known(helper), signing: signed(.anchoredToApple), expected: .browser
        ),
        Case(
            "an app whose own program has the listed signature", actor: app("/Applications/Example Copy.app"),
            path: known("/Applications/Example Copy.app" + inside), signing: signed(.anchoredToApple),
            expected: .browser
        ),
        Case(
            "a web view in an app", actor: app("/Applications/Example Mail.app"),
            path: known(helper), signing: signed(.anchoredToApple), expected: .browser
        ),
    ]

    /// The session it may have lost may be a browser's, so nothing is kept. A listed browser is still one, and what was
    /// not settled is so for the reason it was.
    @Test(arguments: cases.filter { $0.expected != .kept(.session) }, [JoinFlags(), .provisional])
    func `an answer of no session that may have lost one rules no browser out`(test: Case, other: JoinFlags) throws {
        let expected = test.expected.isKept ? .sessionMayBeLost : test.expected
        #expect(try Self.decision(test, other.union(.mayHaveLostSession)) == expected)
    }

    /// The store asks of a program what the pipeline asked of its connection, and must be told the same. Nobody is
    /// known to sign at this list's place, so an actor in it is a browser by that alone.
    @Test(arguments: cases) func `a program's far ends are kept exactly where its connection's are`(test: Case) {
        let actor = ActorKey(of: test.actor)
        guard actor.kind != .registryAgent, actor.kind != .notKnown else { return }
        let list = MadeProcess.browsers
        let isKept = !list.holds(actor) && list.keepsFarEnds(ofProgramAt: test.path, signing: test.signing)
        #expect(isKept == test.expected.isKept)
    }

    /// macOS's own programs have no team: a signature listed with none is matched by a program that is part of macOS,
    /// and by nothing that only says the same identifier.
    @Test func `a browser's program that is part of macOS is known only as part of macOS`() throws {
        let list = BrowserList(bundlePaths: [], signatures: [BrowserSignature(
            teamIdentifier: nil, signingIdentifier: "com.example.web-helper", programName: "web-helper"
        )])
        let system = Case(
            "",
            actor: .system,
            path: Self.known("/usr/libexec/web-helper"),
            signing: Self.signed(.anchoredToApple, team: nil, isPlatformBinary: true),
            expected: .browser
        )
        #expect(try Self.decision(system, in: list) == .browser)
        let claim = Case("", signing: Self.signed(.anchoredToApple), expected: .kept(.signature))
        #expect(try Self.decision(claim, in: list) == .kept(.signature))
    }

    /// With no file name read, any program whose signature is missing could be the listed one.
    @Test func `a signature listed with no file name holds every program that has none yet`() throws {
        let list = BrowserList(bundlePaths: [], signatures: [BrowserSignature(
            teamIdentifier: "EXAMPLEWEB", signingIdentifier: "com.example.web-helper", programName: nil
        )])
        let unsigned = Case("", signing: .unknown(.notReported), expected: .mayBeBrowser)
        #expect(try Self.decision(unsigned, in: list) == .mayBeBrowser)
    }

    @Test func `an empty list keeps everything whose actor and path are known`() throws {
        let list = BrowserList(bundlePaths: [], signatures: [])
        let unsigned = Case("", signing: .unknown(.notReported), expected: .kept(.path))
        #expect(try Self.decision(unsigned, in: list) == .kept(.path))
    }

    /// Text that was cut at the limit may stand for another text, so it never matches a listed identifier.
    @Test func `an identifier that was cut matches nothing`() throws {
        let long = String(repeating: "a", count: ObservedString.byteLimit + 1)
        let list = BrowserList(bundlePaths: [], signatures: [
            BrowserSignature(teamIdentifier: nil, signingIdentifier: long, programName: nil),
            BrowserSignature(
                teamIdentifier: nil,
                signingIdentifier: ObservedString(long).untrusted,
                programName: nil
            ),
        ])
        let cut = Case(
            "",
            signing: .known(MadeProcess.signature(long, team: nil, isPlatformBinary: true)),
            expected: .kept(.signature)
        )
        #expect(try Self.decision(cut, in: list) == .kept(.signature))
    }

    @Test func `only a listed browser or a kept far end settles the question`() {
        let settled: [BrowserDecision] = [.kept(.session), .kept(.signature), .kept(.path), .browser]
        #expect(settled.map(\.isSettled) == [true, true, true, true])
        #expect(!BrowserDecision.mayBeBrowser.isSettled)
        #expect(!BrowserDecision.unreadInPlace.isSettled)
        #expect(!BrowserDecision.actorNotKnown.isSettled)
        #expect(!BrowserDecision.sessionMayBeLost.isSettled)
        #expect(!BrowserDecision.browser.isKept)
    }
}

extension BrowserRuleTests {
    /// What connects for Safari's pages lies outside Safari's folder. That a program is macOS's is read of a confirmed
    /// signature alone. So of one that wasn't, the file's name tells, as where no signature is there. Nothing changes
    /// for a listed program of a team's, nor for a file of another name.
    @Test func `outside a place an unconfirmed signature costs only a file called like a listed program of macOS's`(
    ) throws {
        func keeps(
            _ team: String?, _ signing: FlowFact<SigningIdentity>, at path: String = "/usr/libexec/web-helper"
        ) throws -> Bool {
            let list = BrowserList(bundlePaths: [], signatures: [BrowserSignature(
                teamIdentifier: team, signingIdentifier: "com.example.web-helper", programName: "web-helper"
            )])
            let program = Case("", actor: .system, path: Self.known(path), signing: signing, expected: .browser)
            let decision = try Self.decision(program, in: list)
            #expect(list.keepsFarEnds(ofProgramAt: program.path, signing: signing) == decision.isKept)
            #expect(decision == .mayBeBrowser || decision == .kept(.path))
            return decision.isKept
        }
        let unconfirmed = [Self.signed(.invalid, team: nil), Self.signed(.notChecked, team: nil)]
        for signing in unconfirmed + [Self.signed(.invalid, team: "EXAMPLETEAM")] {
            #expect(try !keeps(nil, signing))
            #expect(try keeps(nil, signing, at: "/usr/libexec/another"))
            #expect(try keeps("EXAMPLEWEB", signing))
        }
        #expect(try keeps(nil, .known(.ofNobody)))
        #expect(try keeps(nil, Self.signed(.validWithoutAppleAnchor, team: nil)))
    }
}

private extension BrowserRuleTests.Case {
    init(
        _ name: String,
        actor: AttributedActor = .program(path: ObservedString("/opt/example/bin/tool")),
        path: FlowFact<ObservedString> = .known(ObservedString("/opt/example/bin/tool")),
        signing: FlowFact<SigningIdentity> = .known(MadeProcess.signature("com.example.tool", team: "EXAMPLETEAM")),
        expected: BrowserDecision
    ) {
        self.init(testDescription: name, actor: actor, path: path, signing: signing, expected: expected)
    }
}
