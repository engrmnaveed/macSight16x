// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows

extension SessionStart {
    /// The sessions of a stored day that began in it, in time order. One of which it is not known when it began is not
    /// among them (`SessionBeginnings`).
    static func stored(_ frame: FlowDayFrame, in book: DayBook, names: DayNames) -> [SessionStart] {
        let beginnings = SessionBeginnings(frame: frame, clock: book.clock)
        return frame.sessions.sessions
            .compactMap { record in
                beginnings.beginning(of: record.session).map { (record: record, beginning: $0) }
            }
            .filter { $0.beginning.date >= book.ledger.start }
            .sorted { ($0.beginning.date, $0.record.id.rawValue) < ($1.beginning.date, $1.record.id.rawValue) }
            .compactMap { try? stored($0.record, $0.beginning, names: names) }
    }

    private static func stored(
        _ record: FlowSessionRecord,
        _ beginning: SessionBeginnings.Beginning,
        names: DayNames
    ) throws(InputRefusal) -> SessionStart {
        let session = record.session
        let subject = try Subject.stored(
            StoredActor(
                id: record.actorID, actor: session.actor, session: record.id,
                rule: session.rootProgram.recognizedBy.value
            ),
            strength: .observed,
            // It is told of as it starts.
            rootRunning: .known(true),
            names: names
        )
        return try SessionStart(
            subject: subject,
            project: session.folderName,
            start: beginning.date,
            isToTheSecond: beginning.wasSeen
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
