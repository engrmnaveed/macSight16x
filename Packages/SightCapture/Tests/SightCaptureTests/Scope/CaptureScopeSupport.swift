// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import SightNet
import Testing

/// A registry identifier the tests know to be one.
func actorID(_ text: String) -> CaptureActorID {
    CaptureActorID(text)!
}

/// A session's identifier, by number.
func sessionID(_ number: UInt8) -> SessionID {
    SessionID(rawValue: UUID(uuid: (number, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 0)))
}

/// Whom a program runs as and who started it, and what a caller says of it by the one definition: the login wins over
/// root (filter-language.md §12.1).
enum SampleLogin: CaseIterable {
    /// The person who records.
    case own
    /// Root, started by the person who records.
    case root
    case anotherPerson
    /// Root, started by another person.
    case anotherPersonsRoot
    case notKnown

    var isAnotherPersons: Observed<Bool> {
        switch self {
        case .own, .root: .known(false)
        case .anotherPerson, .anotherPersonsRoot: .known(true)
        case .notKnown: .unknown(.notReported)
        }
    }
}

/// Who may be recorded, made up for tests: actors and sessions.
enum SampleCandidates {
    static func actor(
        _ id: String,
        _ name: String,
        _ kind: Observed<CaptureCandidates.Kind> = .known(.agent),
        signed: Bool = true
    ) -> CaptureCandidates.Actor {
        CaptureCandidates.Actor(
            id: actorID(id), name: ObservedString(name), kind: kind, isRecognizedBySignature: signed
        )
    }

    static let claude = actor("claude-code", "Claude Code")
    static let codex = actor("codex", "Codex")
    static let bot = actor("example-bot", "Example Bot", .known(.bot))

    static func session(
        _ number: UInt8,
        _ actor: CaptureCandidates.Actor,
        _ project: Observed<ObservedString?>,
        _ login: SampleLogin = .own
    ) -> CaptureCandidates.Session {
        CaptureCandidates.Session(
            id: sessionID(number), actor: actor, project: project, isAnotherPersons: login.isAnotherPersons
        )
    }

    static func project(_ name: String) -> Observed<ObservedString?> {
        .known(ObservedString(name))
    }

    static let all = CaptureCandidates(
        actors: [
            claude, codex, bot,
            actor("by-path", "By Path", signed: false),
            actor("example-browser", "Example Browser", .known(.browser)),
            actor("browser-by-path", "Browser By Path", .known(.browser), signed: false),
            actor("example-app", "Example App", .known(.app)),
            actor("unsettled", "Unsettled", .unknown(.notReported)),
            // Two entries with one name, which the registry's rules leave to its authors to avoid.
            actor("twin-a", "Twin"), actor("twin-b", "Twin"),
        ],
        sessions: [
            session(1, claude, project("acme-api")),
            session(2, codex, project("acme-api")),
            session(3, claude, project("site")),
            session(4, claude, project("Site")),
            session(5, claude, project("theirs"), .anotherPerson),
            session(6, claude, project("whose"), .notKnown),
            session(7, actor("by-path", "By Path", signed: false), project("by-path")),
            session(8, claude, .known(nil)),
            session(9, claude, .unknown(.notReported)),
            session(10, claude, .known(cut("long"))),
            // The same project as one of the person's own sessions, under another agent and another person's login.
            session(11, codex, project("site"), .anotherPerson),
            session(12, codex, project("as-root"), .root),
            session(13, actor("by-path", "By Path", signed: false), project("their-path"), .anotherPerson),
            session(14, claude, project("their-root"), .anotherPersonsRoot),
        ]
    )
}

/// The scope a filter's text gives, among the sample candidates unless others are named.
func scope(
    _ text: String,
    among candidates: CaptureCandidates = SampleCandidates.all
) throws -> CaptureScope {
    try CaptureScope(parsed(text), among: candidates)
}

/// Why a filter's text gives no scope, or `nil` when it gives one.
func refusal(
    _ text: String,
    among candidates: CaptureCandidates = SampleCandidates.all
) throws -> CaptureScopeRefusal? {
    let filter = try parsed(text)
    do throws(CaptureScopeRefusal) {
        _ = try CaptureScope(filter, among: candidates)
        return nil
    } catch {
        return error
    }
}
