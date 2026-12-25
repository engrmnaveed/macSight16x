// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet
import Testing

/// What the pages say of a day by what they were told of it, in words, made as the pages make them.
struct PageWords {
    /// The words of the pages, as the copy guide's examples write them.
    static let context = SentenceContext(
        reserved: LivedSampleDay.registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
        suffixes: MadeServices.suffixes,
        formatter: SightFormatter(
            locale: Locale(identifier: "en_GB"), calendar: Calendar(identifier: .gregorian), timeZone: .gmt
        )
    )

    let dayStart: Date
    /// How far the day was read, and the moment a page shows it.
    let mark: Watermark
    /// What the day's source can know.
    let source: ProviderCapabilities

    /// The timeline's lines, newest first, as the page shows them and as it reads them aloud.
    func lines(_ inputs: [BurstGrouper.Input], _ depth: Depth) -> [String] {
        ConnectionTimeline.lines(
            of: BurstGrouper.group(inputs), at: mark, depth: depth, context: Self.context, verb: Self.verb(inputs)
        ).map { line in
            let texts = [SentenceReading.Kind.styled, .plain].map { line.sentence.reading($0).text }
            return ([Self.context.formatter.clockTime(line.time)] + texts).joined(separator: " | ")
        }
    }

    /// The verb the page takes for the day, by what the day's sources cover.
    static func verb(_ inputs: [BurstGrouper.Input]) -> ConnectionVerb {
        var coverage = TimelineCoverage()
        for input in inputs {
            switch input {
            case let .connection(record): coverage.count(record)
            case let .lookedOnly(stretch): coverage.count(stretch)
            case .gap, .watermark: break
            }
        }
        return coverage.verb
    }

    /// Where the connections of each of the timeline's rows went, as its cells at 4× and its detail say it.
    func places(_ inputs: [BurstGrouper.Input]) -> [String] {
        BurstGrouper.group(inputs).compactMap { burst in
            ConnectionRow(burst, session: nil, context: Self.context).map { row in
                let cells = [row.destination.title, row.destination.detail, row.detail.host].map { $0?.text ?? "-" }
                return (cells + [row.detail.port ?? "-"]).joined(separator: " | ")
            }
        }
    }

    /// The destinations list in words: its sentences, then each row's cells.
    struct Network: Equatable {
        let sentences: [String?]
        let rows: [String]
    }

    func network(_ inputs: [BurstGrouper.Input]) throws -> Network {
        let day = ledger(inputs)
        let source = source.coverage.existence
        let summary = try #require(LedgerSummary(day, source: source, beganAtErase: false, context: Self.context))
        let sentences = [summary.headline, summary.stopped, summary.closing] + summary.notes
        let rows = LedgerFold(day, isOpen: true, context: Self.context).all.map { entry in
            let row = DestinationRow(entry, context: Self.context)
            return [
                row.group.title, row.title.sentence.text, row.detail?.sentence.text ?? "-", row.users.text.text,
                row.data.text, row.firstSeen.text, row.status.text, "\(entry.connections)",
            ].joined(separator: " | ")
        }
        return Network(sentences: sentences.map { $0?.text }, rows: rows)
    }

    /// The programs list in words: each program's row, and the one for what never left this Mac.
    func programs(_ inputs: [BurstGrouper.Input]) -> [(kind: Subject.Kind?, text: String)] {
        let day = ledger(inputs)
        let programs = LedgerByProgram(day)
        var rows: [(kind: Subject.Kind?, text: String)] = []
        for program in ProgramFold(programs, isOpen: true, context: Self.context).shown {
            let row = ProgramRow(program, of: day, context: Self.context)
            let counts = [row.title, row.moreWhenClosed, row.moreWhenOpened].map { $0?.text ?? "-" }
            let lines = row.lines.map { [$0.place.sentence.text, $0.network?.text ?? "-"].joined(separator: ", ") }
            let words = [row.name.text] + counts + lines + row.notes.map(\.text) + [row.lastSeen]
            rows.append((row.kind, words.joined(separator: " | ")))
        }
        if let thisMac = ThisMacRow(programs, of: day, context: Self.context) {
            rows.append((nil, [thisMac.sentence.text, thisMac.lastSeen].joined(separator: " | ")))
        }
        return rows
    }

    /// The day's destinations: everyone's, or those of one session as its page has them.
    func ledger(_ inputs: [BurstGrouper.Input], _ scope: LedgerScope = .wholeDay) -> LedgerDay {
        var ledger = DestinationLedger(start: dayStart, scope: scope)
        ledger.apply(inputs)
        return ledger.day(at: mark.now)
    }
}
