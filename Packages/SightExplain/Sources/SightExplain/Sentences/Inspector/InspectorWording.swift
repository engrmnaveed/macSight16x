// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What the inspector's words are made from: the inspection, the connection as a line of its own, the time now and the
/// context names and numbers go through. The path, the fields and the summary all read it, so they cannot disagree.
struct InspectorWording {
    let inspection: ConnectionInspection

    /// The connection grouped alone, with the gaps in observing, by the grouper that makes the rows, so that its
    /// verdict, its amounts and its summary are those of a row of this one connection.
    let burst: Burst

    let watermark: Watermark
    let context: SentenceContext

    /// The wording of an inspection, or `nil` if the connection makes no line.
    init?(
        _ inspection: ConnectionInspection,
        gaps: [StreamGap],
        at watermark: Watermark,
        context: SentenceContext
    ) {
        let bursts = BurstGrouper.group(
            [.connection(inspection.connection)] + gaps.map(BurstGrouper.Input.gap) + [.watermark(watermark)]
        )
        guard let burst = bursts.first, bursts.count == 1 else { return nil }
        self.inspection = inspection
        self.burst = burst
        self.watermark = watermark
        self.context = context
    }

    var connection: ConnectionActivity {
        inspection.connection
    }

    var now: Date {
        watermark.now
    }

    /// Whether another account's program made the connection, which is then shown by its address alone
    /// (`../decisions.md` #62 a).
    var isAnotherAccounts: Bool {
        connection.subject.account == .another
    }

    /// Whether where the connection went is not kept, as for a browser's own (`../decisions.md` #98). The words then
    /// say "Not kept", as every other line does, and never "Not known".
    var isNotKept: Bool {
        connection.destination.naming == .notKept
    }

    /// What kind of actor the words call it, for the chip beside its name: never more than the name's own words say
    /// (`Subject.actorPhrase`). A program left over from an agent's session, or one from a session that is not known to
    /// be running, is a program there, so it is one here.
    var kind: Subject.Kind {
        connection.subject.acts ? kindOfActor : .program
    }

    /// The kind of the actor the first sightings are about: the agent, also where a program left over from its session
    /// made the connection. A program that only looks like part of macOS is a program.
    var kindOfActor: Subject.Kind {
        let subject = connection.subject
        return subject.kind == .system && subject.basis.strength != .observed ? .program : subject.kind
    }

    /// The process that made the connection, if it is known.
    var maker: InspectedProcess? {
        guard case let .known(chain) = inspection.processes else { return nil }
        return chain.process
    }

    /// The name of a process of the chain, or `nil` when it is not known. A name that reads as another's says so ("a
    /// program named macOS"), but for the actor's own process bearing the actor's own name: a registry entry's name on
    /// the process the entry was recognized by.
    func name(of process: InspectedProcess, atStart: Bool) -> String? {
        guard case let .known(name) = process.name else { return nil }
        let named = SentenceName(observed: name, reserved: context.reserved)
        if case let .registered(entry) = connection.subject.name, isActorsOwn(process), entry.name == name {
            return named.placed(.tool, bracketed: false)
        }
        return named.actorPhrase(atStart: atStart, slot: .tool)
    }

    private func isActorsOwn(_ process: InspectedProcess) -> Bool {
        process.key == inspection.actorProcess || (process == maker && connection.tool == .subjectItself)
    }

    func processID(_ process: InspectedProcess) -> String {
        context.formatter.processID(Int(process.key.pid))
    }

    /// The far end as one text, the address alone where the port is not known, or `nil` when neither is.
    var farEnd: String? {
        if case let .known(endpoint) = connection.remote {
            return endpoint.sentenceText(formatter: context.formatter)
        }
        guard case let .address(address, _) = connection.destination.naming else { return nil }
        return address.sentenceText
    }

    /// A time of day, or `nil` for one the formatter cannot write.
    func clock(_ date: Date, seconds: Bool) -> String? {
        let formatter = context.formatter
        let text = seconds ? formatter.clockTimeWithSeconds(date) : formatter.clockTime(date)
        return text == SightFormatter.placeholder ? nil : text
    }

    /// Whether a date falls today or yesterday, which the formatter's day says in a word.
    func isRecentDay(_ date: Date) -> Bool {
        let calendar = context.formatter.calendar
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        return calendar.isDate(date, inSameDayAs: now)
            || yesterday.map { calendar.isDate(date, inSameDayAs: $0) } == true
    }
}
