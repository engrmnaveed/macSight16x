// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows

extension SessionStart {
    /// The sessions of a stored day that were seen to start in it, in time order. One that Sight first saw already
    /// running is not among them: when it started is not known.
    static func stored(_ sessions: [FlowSessionRecord], in book: DayBook, names: DayNames) -> [SessionStart] {
        sessions
            .filter { $0.session.firstSeenIsStart && $0.session.firstSeen >= book.start }
            .sorted { ($0.session.firstSeen, $0.id.rawValue) < ($1.session.firstSeen, $1.id.rawValue) }
            .compactMap { try? stored($0, by: book.clock, names: names) }
    }

    private static func stored(
        _ record: FlowSessionRecord,
        by clock: DayClock,
        names: DayNames
    ) throws(InputRefusal) -> SessionStart {
        let session = record.session
        let subject = try Subject.stored(
            StoredActor(id: record.actorID, actor: session.actor, session: record.id, rule: session.root.rule),
            strength: .observed,
            // It is told of as it starts.
            rootRunning: .known(true),
            names: names
        )
        return try SessionStart(
            subject: subject,
            project: session.folderName,
            start: clock.shown(session.firstSeen)
        )
    }
}

private extension FlowSession {
    /// The name of its project's folder, or why there is none to say. A session without a project, one whose path was
    /// cleared by its age, and one whose path was cut have none.
    var folderName: Observed<ObservedString> {
        guard case let .known(project) = project else { return .unknown(project.unknownCode?.reason ?? .notReported) }
        guard let path = project.path, !path.isTruncated, let name = path.untrusted.split(separator: "/").last else {
            return .unknown(.notReported)
        }
        return .known(ObservedString(String(name)))
    }
}
