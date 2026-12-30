// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows

/// A made-up process of a made-up world, with what the pipeline can find out about it and when. Whether it is a
/// browser's is a plain fact of its kind, which no rule of the package is asked for.
struct WorldProcess {
    enum Kind: CaseIterable {
        case app, tool, program, browser, helper
        /// A program that is no browser's, whose file is called what a listed one's is.
        case lookalike
        /// A copy of a listed browser's program under another name, which only its signature shows.
        case renamed
        /// A program that somebody put into the listed browser, and one elsewhere that the browser started. Both are
        /// signed by somebody else, and the session seam says of both that they are the browser.
        case planted, started

        // What follows runs in a session of its own, by the program that session was recognized by.

        /// The listed browser itself, which an agent on no list started.
        case agentsBrowser
        /// A tool of an agent with a listed browser's signature.
        case listedAgents
        /// A tool of an agent the person added, which is the example browser.
        case toldBrowsers
        /// A tool of an agent the person added, which is the example app: a browser only by the longer list.
        case toldApps
        /// A tool of the registry's agent that lies in the example browser's bundle, which makes it none.
        case bundledAgents
        /// A tool of an agent on no list, whose signature is read late, or never.
        case lateAgents
        /// The same of an agent with a listed browser's signature.
        case lateListedAgents
        /// A tool of an agent on no list, of which no answer says anything from some moment on.
        case forgottenAgents
        /// A tool of an agent of which no answer ever says anything.
        case unknownAgents
    }

    let kind: Kind
    var made: MadeProcess

    init(_ kind: Kind, _ pid: Int32) {
        self.kind = kind
        made = switch kind {
        case .app: .app(pid)
        case .tool: .tool(pid)
        case .browser, .agentsBrowser: .browser(pid)
        case .helper: .helper(pid)
        case .lookalike: MadeProcess(pid: pid, path: "/opt/example/bin/web-helper")
        case .renamed: .renamed(pid)
        case .planted: .planted(pid)
        case .started: .started(pid)
        default: MadeProcess(pid: pid)
        }
        if let program = Self.rootProgram(of: kind) {
            made.session = SessionRoot(
                process: MadeProcess(pid: pid + 1000).key,
                agent: kind == .toldBrowsers || kind == .toldApps ? MadeSession.toldKey : Fixture.agentKey,
                rule: .codeSignature
            )
            made.rootProgram = program
        }
    }

    /// The program that the session of its own was recognized by; `nil` for a kind that has none.
    private static func rootProgram(of kind: Kind) -> SessionRootProgram? {
        switch kind {
        case .app, .tool, .program, .browser, .helper, .lookalike, .renamed, .planted, .started: nil
        case .listedAgents, .lateListedAgents: MadeSession.listedProgram
        case .toldBrowsers, .bundledAgents: MadeSession.openerProgram
        case .toldApps: SessionRootProgram(
                path: .known(ObservedString(MadeProcess.app(1).path)), signing: .known(MadeProcess.app(1).signing)
            )
        case .agentsBrowser, .lateAgents, .forgottenAgents, .unknownAgents: MadeSession.agentProgram
        }
    }

    /// Whether where it connects may never be stored, by the list every world starts with. A renamed copy's may, until
    /// its signature is known.
    var isBrowser: Bool {
        switch kind {
        case .browser, .helper, .listedAgents, .toldBrowsers, .lateListedAgents: true
        case .app, .tool, .program, .lookalike, .renamed, .planted, .started, .agentsBrowser, .toldApps,
             .bundledAgents, .lateAgents, .forgottenAgents, .unknownAgents: false
        }
    }

    /// Who its connections are by, once all is known: whom the seam names, but for a program that is not the browser it
    /// is taken for. Of one in the browser's folder only its signature says that it is not.
    var actor: AttributedActor {
        kind == .started || (kind == .planted && isSignatureRead)
            ? .program(path: ObservedString(made.path)) : made.actor
    }

    /// Whether where it connects may not be stored either once the longer list is in use.
    var isBrowserByLongerList: Bool {
        isBrowser || kind == .app || kind == .toldApps
    }

    /// Whether its signature becomes known: it comes, and before the process is gone.
    var isSignatureRead: Bool {
        made.knownAt != nil && made.signedAt.map { $0 <= made.exitAt ?? .infinity } == true
    }

    /// Whether where it connects may never be stored, whatever the process is: a session of it may have been lost, and
    /// that may have been a browser's.
    var isInDoubt: Bool {
        made.mayHaveLostSession
    }

    /// When it can first be known whether it is a browser; `nil` when it never can.
    var settles: Double? {
        guard let known = made.knownAt, !isInDoubt else { return nil }
        switch kind {
        case .helper, .lookalike, .browser, .planted:
            return isSignatureRead ? made.signedAt.map { max(known, $0) } : nil
        case .lateAgents, .lateListedAgents:
            return made.rootSignedAt.map { max(known, $0) }
        case .forgottenAgents:
            return made.rootForgottenAt.flatMap { known < $0 ? known : nil }
        case .unknownAgents:
            return nil
        case .app, .tool, .program, .renamed, .started, .agentsBrowser, .listedAgents, .toldBrowsers, .toldApps,
             .bundledAgents:
            return known
        }
    }

    /// Whether it can be known so long after a moment that a connection first reported then is not kept waiting too
    /// long.
    func settlesInTime(for taken: Double) -> Bool {
        // It is asked about every second, the first time after four tenths of one, for fifteen.
        guard let settles, settles <= taken + 13 else { return false }
        return made.rootForgottenAt.map { max(settles, taken) + 2 < $0 } ?? true
    }

    /// When nothing more can be learned of it; `nil` when that never comes.
    var isFinal: Double? {
        guard let known = made.knownAt, let rootSignedAt = made.rootSignedAt else { return nil }
        return [made.signedAt, made.exitAt].compactMap(\.self).min().map { max(known, $0, rootSignedAt) }
    }
}

extension WorldProcess {
    /// The processes of a world, each known, signed and gone at moments of its own.
    static func made(_ random: inout SeededGenerator) -> [WorldProcess] {
        let length = FlowWorld.length
        return (100 ..< Int32(120)).map { pid in
            // Two renamed copies at the least, whose signatures come late: the rarest case to be put right in time.
            let drawn = Kind.allCases.randomElement(using: &random) ?? .app
            var process = WorldProcess(pid < 102 ? .renamed : drawn, pid)
            let known: Double? = switch Int.random(in: 0 ..< 10, using: &random) {
            case 0: nil
            case 1 ... 4: random.seconds(0 ... length)
            default: 0
            }
            process.made.knownAt = known
            let isSignedLate = random.oneIn(2) || process.kind == .renamed
            process.made.signedAt = random.oneIn(6) ? nil : (known ?? 0) + (isSignedLate ? random.seconds(0 ... 40) : 0)
            process.made.exitAt = random.oneIn(4) ? random.seconds(0 ... length) : nil
            switch process.kind {
            case .lateAgents, .lateListedAgents:
                process.made.rootSignedAt = random.oneIn(6) ? nil : (known ?? 0) + random.seconds(0 ... 40)
            case .forgottenAgents:
                process.made.rootForgottenAt = random.seconds(20 ... length)
            case .unknownAgents:
                process.made.rootForgottenAt = 0
            default:
                break
            }
            // Only an answer that names no session can say that it may have lost one.
            process.made.mayHaveLostSession = process.made.session == nil && random.oneIn(8)
            return process
        }
    }
}
