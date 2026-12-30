// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet

/// A made-up process as it truly is, and when the session seam and the provider come to know it. Paths, teams and
/// identifiers are invented.
struct MadeProcess {
    var pid: Int32
    var path = "/opt/example/bin/example-tool"
    /// The bundle it is in, when it is an app's.
    var bundle: String?
    /// The session it is in, when it is an agent's.
    var session: SessionRoot?
    /// The program that session was recognized by, as the seam says it.
    var rootProgram = MadeSession.agentProgram
    var signing = MadeProcess.signature("com.example.tool", team: "EXAMPLETEAM")
    /// When the seam first answers for it, in seconds of the pipeline's clock; `nil` when it never does.
    var knownAt: Double? = 0
    /// When its signature is known; `nil` when it never is.
    var signedAt: Double? = 0
    /// When it exits, in seconds of the pipeline's clock.
    var exitAt: Double?
    /// When the seam knows the signature of its session's program; `nil` when it never does.
    var rootSignedAt: Double? = 0
    /// From when on the seam says nothing of that program any more, whatever it said before.
    var rootForgottenAt: Double?
    /// Whether the seam says that it may have let go of a session the process is in.
    var mayHaveLostSession = false

    var key: ProcessKey {
        ProcessKey(pid: pid, startMicroseconds: 1_799_990_000_000_000 + Int64(pid))
    }

    var actor: AttributedActor {
        if let session {
            return .session(session)
        }
        return bundle.map { .app(bundlePath: ObservedString($0)) } ?? .program(path: ObservedString(path))
    }

    static func signature(
        _ identifier: String,
        team: String?,
        validity: SignatureValidity = .anchoredToApple,
        isPlatformBinary: Bool = false,
        isAdHoc: Bool = false
    ) -> SigningIdentity {
        SigningIdentity(
            signingIdentifier: ObservedString(identifier),
            teamIdentifier: team.map { ObservedString($0) },
            isPlatformBinary: isPlatformBinary,
            isAdHoc: isAdHoc,
            validity: validity
        )
    }

    /// An app of the person's.
    static func app(_ pid: Int32, _ bundle: String = "/Applications/Example.app") -> MadeProcess {
        MadeProcess(pid: pid, path: bundle + "/Contents/MacOS/Example", bundle: bundle)
    }

    /// The example browser, which `MadeProcess.browsers` lists by its bundle.
    static func browser(_ pid: Int32) -> MadeProcess {
        var process = app(pid, "/Applications/Example Browser.app")
        process.signing = signature("com.example.browser", team: "EXAMPLEWEB")
        return process
    }

    /// A program that does the browser's networking from outside its bundle, which the list has by its signature.
    static func helper(_ pid: Int32) -> MadeProcess {
        MadeProcess(
            pid: pid,
            path: "/Library/Example/web-helper",
            signing: signature("com.example.web-helper", team: "EXAMPLEWEB")
        )
    }

    /// A copy of that program under another name: only its signature shows whose it is.
    static func renamed(_ pid: Int32, signedAt: Double? = 0) -> MadeProcess {
        MadeProcess(pid: pid, path: "/opt/copy/renamed", signing: helper(pid).signing, signedAt: signedAt)
    }

    /// A tool that the example agent's session runs.
    static func tool(_ pid: Int32, in session: SessionRoot = Fixture.root) -> MadeProcess {
        MadeProcess(pid: pid, session: session)
    }

    /// The browsers of the tests: one bundle, and one program outside it known by its signature and its file's name.
    static let browsers = BrowserList(
        bundlePaths: [ObservedString("/Applications/Example Browser.app")],
        signatures: [BrowserSignature(
            teamIdentifier: "EXAMPLEWEB",
            signingIdentifier: "com.example.web-helper",
            programName: "web-helper"
        )]
    )

    /// The same, where it is known who signs the browser at that place. In `browsers` nobody is, and its place covers
    /// whatever is there.
    static let signedBrowsers = BrowserList(
        bundlePaths: [ObservedString("/Applications/Example Browser.app")],
        signer: .team("EXAMPLEWEB"),
        signatures: browsers.signatures
    )

    /// A program that somebody put into the example browser. The session seam goes by the place and says that it is
    /// that browser.
    static func planted(_ pid: Int32, signedAt: Double? = 0) -> MadeProcess {
        MadeProcess(
            pid: pid,
            path: "/Applications/Example Browser.app/Contents/Helpers/planted",
            bundle: "/Applications/Example Browser.app",
            signedAt: signedAt
        )
    }

    /// A program elsewhere that the example browser started, which the seam says is that browser too.
    static func started(_ pid: Int32, signedAt: Double? = 0) -> MadeProcess {
        MadeProcess(pid: pid, bundle: "/Applications/Example Browser.app", signedAt: signedAt)
    }

    /// Whether it is a copy of a listed browser's program outside a session, which only its signature shows.
    var isRenamed: Bool {
        path == Self.renamed(pid).path && session == nil && signing == Self.helper(1).signing
    }

    /// What the seam says of it at a moment, given in seconds of the pipeline's clock.
    func answer(at elapsed: Double) -> FlowAnswer {
        guard let knownAt, knownAt <= elapsed else { return .notYet }
        let answered = SessionAttribution.answered(ProcessAnswer(
            attribution: attribution, mayHaveLostSession: mayHaveLostSession,
            rootProgram: session == nil ? nil : rootProgram(at: elapsed)
        ))
        return FlowAnswer(answered, [record(at: elapsed)], answered, of: key)
    }

    /// What the seam knows at a moment of the program its session was recognized by.
    func rootProgram(at elapsed: Double) -> SessionRootProgram {
        guard rootForgottenAt.map({ elapsed < $0 }) ?? true else { return .notKnown }
        guard let rootSignedAt, rootSignedAt <= elapsed else {
            return SessionRootProgram(path: rootProgram.path, signing: .unknown(.notReported))
        }
        return rootProgram
    }

    private var attribution: Attribution {
        Attribution(
            process: key,
            actor: actor,
            enclosing: session == nil ? nil : SessionChain.none,
            link: session == nil ? .itself : .ancestor(depth: 1),
            walkEnd: .launchd,
            responsibility: .itself
        )
    }

    /// Its record at a moment, on the stream's clock.
    func record(at elapsed: Double) -> ObservedProcess {
        // A process that is gone is not read again, so a signature that would come after its exit never does.
        let isSigned = signedAt.map { $0 <= min(elapsed, exitAt ?? elapsed) } ?? false
        let exit = exitAt.flatMap { $0 <= elapsed ? ProcessExit(time: CoreBench.streamTime($0), isExact: false) : nil }
        return ObservedProcess(
            key: key,
            source: .sampling,
            parent: .unknown(.notReported),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString(path)),
            name: .known(ObservedString("example-tool")),
            signing: isSigned ? .known(signing) : .unknown(.notReported),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: CoreBench.streamTime(0),
            lastSeen: CoreBench.streamTime(max(0, elapsed)),
            exit: exit
        )
    }
}
