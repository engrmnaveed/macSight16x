// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet

/// A made-up process that connects, and when the session seam comes to know it: for tests of the pipeline over a real
/// store. Times are in seconds after `Made.time(0)`.
struct PipelineProgram {
    let pid: Int32
    let path: String
    /// The bundle it is in, when it is an app's.
    var bundle: String?
    /// Where the program is that is responsible for it, when that is in no app and the seam names it in its place.
    var responsible: String?
    /// The session it is in, when it is an agent's.
    var session: SessionRoot?
    var identifier = "com.example.tool"
    var team = "EXAMPLETEAM"
    /// When the seam first answers for it, and when its signature is known; `nil` when that never is.
    var knownAt: Double? = 0
    var signedAt: Double? = 0
    /// The actor the seam names before its signature is known, when that is another one.
    var takenFor: AttributedActor?
    /// When it exits, if it does.
    var exitsAt: Double?

    // What follows is of the session it is in, when it is in one.

    /// The program that session was recognized by, and when its signature is known; `nil` when that never is.
    var rootProgram = PipelineProgram.agentProgram
    var rootSignedAt: Double? = 0
    /// Where another copy of that program is, which the session's process runs when Sight starts again.
    var otherCopy: Observed<ObservedString>?
    /// Whether that program is a listed browser: a plain fact, which no rule of the packages is asked for.
    var isBrowsersSession = false

    /// The program of the example agent, which is on no list of browsers.
    static let agentProgram = SessionRootProgram(
        path: .known(ObservedString("/opt/example/bin/example-agent")),
        signing: .known(SigningIdentity(
            signingIdentifier: ObservedString("com.example.agent"),
            teamIdentifier: ObservedString("EXAMPLETEAM"),
            isPlatformBinary: false,
            isAdHoc: false,
            validity: .anchoredToApple
        ))
    )

    /// The browser of the tests, by its bundle, and a program that connects for it from outside the bundle. The default
    /// browser is another app, which runs nothing here.
    static let browserBundle = "/Applications/Browser.app"
    static let defaultBundle = "/Applications/Default Browser.app"
    static let browsers = BrowserList(
        defaultBrowser: ObservedString(defaultBundle),
        bundlePaths: [ObservedString(browserBundle)],
        signatures: [BrowserSignature(
            teamIdentifier: "EXAMPLETEAM", signingIdentifier: "com.example.web-helper", programName: "web-helper"
        )]
    )

    static func app(_ pid: Int32, _ name: String = "Example") -> PipelineProgram {
        let bundle = "/Applications/\(name).app"
        return PipelineProgram(pid: pid, path: bundle + "/Contents/MacOS/\(name)", bundle: bundle)
    }

    static func browser(_ pid: Int32) -> PipelineProgram {
        app(pid, "Browser")
    }

    static func helper(_ pid: Int32) -> PipelineProgram {
        PipelineProgram(pid: pid, path: "/Library/Example/web-helper", identifier: "com.example.web-helper")
    }

    /// A copy of that program under another name, which only its signature shows.
    static func renamed(_ pid: Int32, signedAt: Double? = nil) -> PipelineProgram {
        PipelineProgram(
            pid: pid, path: "/opt/copy/renamed", identifier: "com.example.web-helper", signedAt: signedAt
        )
    }

    static func tool(_ pid: Int32) -> PipelineProgram {
        PipelineProgram(pid: pid, path: "/opt/example/bin/example-tool", session: Made.root())
    }

    /// A tool of a session of its own.
    private static func tool(_ pid: Int32, of agent: AgentKey, at path: String, _ identifier: String)
        -> PipelineProgram
    {
        var made = tool(pid)
        made.session = SessionRoot(process: Made.processKey(pid + 1000), agent: agent, rule: .codeSignature)
        made.rootProgram = SessionRootProgram(
            path: .known(ObservedString(path)), signing: .known(Made.signing(identifier))
        )
        return made
    }

    /// A tool of an agent of the registry whose program's signature is read late, or never.
    static func lateAgents(_ pid: Int32, signedAt: Double?) -> PipelineProgram {
        var made = tool(pid, of: Made.root().agent, at: Made.rootPath, "com.example.agent")
        made.rootSignedAt = signedAt
        return made
    }

    /// The same of an agent with a listed browser's signature.
    static func listedAgents(_ pid: Int32, signedAt: Double?) -> PipelineProgram {
        var made = tool(pid, of: Made.root().agent, at: "/opt/example/bin/web-agent", "com.example.web-helper")
        made.rootSignedAt = signedAt
        made.isBrowsersSession = true
        return made
    }

    /// A tool of an agent the person added, whose process runs one copy of its program or another.
    static func copiedAgents(_ pid: Int32) -> PipelineProgram {
        var made = tool(pid, of: ToldLife.session.agent, at: "/opt/example/bin/helper", "com.example.told")
        made.otherCopy = .known(ObservedString("/Applications/Example.app/Contents/MacOS/helper"))
        return made
    }

    /// A tool of an agent the person added, whose program is in an app.
    static func toldAgents(_ pid: Int32, inApp bundle: String) -> PipelineProgram {
        tool(pid, of: ToldLife.session.agent, at: bundle + "/Contents/MacOS/agent", "com.example.told")
    }

    /// The same where that app is the browser of the tests.
    static func toldBrowsers(_ pid: Int32) -> PipelineProgram {
        var made = toldAgents(pid, inApp: browserBundle)
        made.isBrowsersSession = true
        return made
    }

    var key: ProcessKey {
        Made.processKey(pid)
    }

    /// Whether its connections are a listed browser's: in a session by the program that session was recognized by.
    var isBrowser: Bool {
        guard session == nil else { return isBrowsersSession }
        return bundle == Self.browserBundle || identifier == "com.example.web-helper"
    }

    /// Sight was off, and the session's process runs the other copy since.
    mutating func changeCopy() {
        guard let copy = otherCopy else { return }
        otherCopy = rootProgram.path
        rootProgram = SessionRootProgram(path: copy, signing: rootProgram.signing)
    }

    /// What the seam knows of that session's program at a moment.
    private func rootProgram(at now: Double) -> SessionRootProgram {
        let isSigned = rootSignedAt.map { $0 <= now } ?? false
        return SessionRootProgram(
            path: rootProgram.path, signing: isSigned ? rootProgram.signing : .unknown(.notReported)
        )
    }

    /// Whether nothing but its signature shows that.
    var isShownBySignature: Bool {
        isBrowser && (takenFor != nil || path == "/opt/copy/renamed")
    }

    var actor: AttributedActor {
        if let session {
            return .session(session)
        }
        return bundle.map { .app(bundlePath: ObservedString($0)) }
            ?? .program(path: ObservedString(responsible ?? path))
    }

    /// What the seam says of it at a moment.
    func answer(at now: Double) -> FlowAnswer {
        guard let knownAt, knownAt <= now else { return .notYet }
        let isSigned = signedAt.map { $0 <= now } ?? false
        let answered = SessionAttribution.answered(ProcessAnswer(
            attribution: Attribution(
                process: key,
                actor: isSigned ? actor : takenFor ?? actor,
                enclosing: session == nil ? nil : SessionChain.none,
                link: session == nil ? .itself : .ancestor(depth: 1),
                walkEnd: .launchd,
                responsibility: .itself
            ),
            mayHaveLostSession: false,
            rootProgram: session == nil ? nil : rootProgram(at: now)
        ))
        return FlowAnswer(answered, [record(at: now, isSigned: isSigned)], answered, of: key)
    }

    private func record(at now: Double, isSigned: Bool) -> ObservedProcess {
        ObservedProcess(
            key: key,
            source: .sampling,
            parent: .unknown(.notReported),
            ownerUserID: .known(501),
            executablePath: .known(ObservedString(path)),
            name: .known(ObservedString("example-tool")),
            signing: isSigned ? .known(SigningIdentity(
                signingIdentifier: ObservedString(identifier),
                teamIdentifier: ObservedString(team),
                isPlatformBinary: false,
                isAdHoc: false,
                validity: .anchoredToApple
            )) : .unknown(.notReported),
            workingDirectory: .unknown(.notReported),
            responsible: .unknown(.notReported),
            firstSeen: StoreBench.streamTime(0),
            lastSeen: StoreBench.streamTime(max(0, now)),
            exit: exitsAt.flatMap { $0 <= now ? ProcessExit(time: StoreBench.streamTime($0), isExact: false) : nil }
        )
    }
}

/// A connection of such a process, as a provider reports it.
struct PipelineFlow {
    /// A host only a browser reaches, looked for in the store's files afterwards (`copiesOfBrowsersHost()`).
    static let browsersHost = "xkq7-only-the-browser-reached-this.example.net"

    var number: Int
    let process: ProcessKey
    var source = ConnectionProviderID.sampling
    var firstSeen = 0.0
    var hostName: String?

    init(_ number: Int, _ program: PipelineProgram, at firstSeen: Double = 0, host: String? = nil) {
        self.init(number, of: program.key, at: firstSeen, host: host)
    }

    init(_ number: Int, of process: ProcessKey, at firstSeen: Double = 0, host: String? = nil) {
        self.number = number
        self.process = process
        self.firstSeen = firstSeen
        hostName = host
        if host != nil {
            source = .contentFilter
        }
    }

    var id: ConnectionID {
        let own = withUnsafeBytes(of: UInt32(number).bigEndian, Array.init)
        return ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, own[0], own[1], own[2], own[3]
        )))
    }

    var remote: Endpoint {
        Made.address(UInt8(number % 250))
    }

    /// Its record at a moment. A provider that is told of each connection gives exact times and counts.
    func record(lastSeen: Double? = nil, end: Double? = nil) -> ObservedConnection {
        let hasLooks = source == .sampling
        return ObservedConnection(
            id: id,
            source: source,
            process: .known(process),
            transport: .tcp,
            local: .known(Endpoint(address: .ipv4(192, 0, 2, 10), port: 51000)),
            remote: .known(remote),
            direction: .known(.outbound),
            hostName: hostName.map { .known(ObservedHostName(name: ObservedString($0), source: .flow)) }
                ?? .unknown(hasLooks ? .notCovered : .notReported),
            bytes: hasLooks ? .unknown(.notCovered) : .known(ByteCounts(sent: 10, received: 20)),
            firstSeen: StoreBench.streamTime(firstSeen),
            firstSeenIsStart: !hasLooks,
            lastSeen: StoreBench.streamTime(lastSeen ?? end ?? firstSeen),
            end: end.map { ConnectionEnd(time: StoreBench.streamTime($0), isExact: !hasLooks) },
            sighted: hasLooks ? true : nil
        )
    }
}
