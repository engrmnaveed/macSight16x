// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

/// Words the rows of the destinations card, each once for as long as what it says stays the same (views.md §15.4).
///
/// Only the rows that show are worded (`LedgerFold`, `ProgramFold`). A row is worded again only when its facts change,
/// or what its words hang on besides them (`ActivityWording.GapWords`): the day, and the Mac's time zone, calendar,
/// locale and clock.
struct NetworkCardWords: Sendable {
    private var places: [LedgerPlace: WordedPlace] = [:]
    private var programs: [LedgerProgram.Key: WordedProgram] = [:]
    private var wordedWith: ActivityWording.GapWords?
    private var identities = NetworkIdentities()

    /// A place's row, with the facts it was made from.
    private struct WordedPlace {
        let entry: LedgerEntry
        let row: NetworkRow
    }

    /// A program's row, with the facts it was made from.
    private struct WordedProgram {
        let program: LedgerProgram
        /// Whether the day was read less far than now, which is part of when the program was last seen.
        let isBehind: Bool
        let row: NetworkProgramRow
    }

    /// The card of a day, and how many of its rows were worded for it.
    struct Made {
        let card: NetworkList.Card
        let fold: NetworkFold?
        /// What is said under the rows of what the day does not list.
        let notListed: [String]
        let worded: Int
    }

    /// Whether nothing of any day is kept: no row and no number.
    var isEmpty: Bool {
        places.isEmpty && programs.isEmpty && identities.isEmpty
    }

    /// Lets go of the rows and their numbers. The numbers go on, so none is given twice.
    mutating func forget() {
        places = [:]
        programs = [:]
        wordedWith = nil
        identities.keep([])
    }

    /// The card of a day: by program where no source of the day has names (`LedgerCoverage.hasNoNames`), and by place
    /// on any other. What the sources cover decides it alone, never what the rows hold (the lead's rulings R1 and R3 on
    /// M2-13), so a day of addresses is never shown by place. By program, the apps of `agentsInside` have their mark.
    mutating func card(
        of day: LedgerDay,
        agentsInside: AgentsInside,
        isOpen: Bool,
        context: SentenceContext
    ) -> Made {
        let words = ActivityWording.GapWords(at: day.start, formatter: context.formatter)
        if words != wordedWith {
            places = [:]
            programs = [:]
            wordedWith = words
        }
        return day.coverage.hasNoNames
            ? byProgram(LedgerByProgram(day, agentsInside: agentsInside), of: day, isOpen: isOpen, context: context)
            : byPlace(day, isOpen: isOpen, context: context)
    }

    private mutating func byPlace(_ day: LedgerDay, isOpen: Bool, context: SentenceContext) -> Made {
        let fold = LedgerFold(day, isOpen: isOpen, context: context)
        var made: [LedgerPlace: WordedPlace] = [:]
        var worded = 0
        let rows = fold.shown.map { entry in
            let id = identities.identity(of: .place(entry.place))
            if let kept = places[entry.place], kept.entry == entry, kept.row.id == id {
                made[entry.place] = kept
                return kept.row
            }
            let row = NetworkRow(DestinationRow(entry, context: context), id: id)
            made[entry.place] = WordedPlace(entry: entry, row: row)
            worded += 1
            return row
        }
        places = made
        programs = [:]
        identities.keep(day.entries.map { .place($0.place) })
        return Made(
            card: .byPlace(NetworkLedger(rows: rows)),
            fold: NetworkFold(footer: fold.footer, showAll: fold.showAll),
            notListed: day.placesNotListed(context: context).map(\.text),
            worded: worded
        )
    }

    private mutating func byProgram(
        _ turned: LedgerByProgram,
        of day: LedgerDay,
        isOpen: Bool,
        context: SentenceContext
    ) -> Made {
        let fold = ProgramFold(turned, isOpen: isOpen, context: context)
        let isBehind = day.coverage.isBehind
        var made: [LedgerProgram.Key: WordedProgram] = [:]
        var worded = 0
        let rows = fold.shown.map { program in
            let id = identities.identity(of: .program(program.key))
            if let kept = programs[program.key], kept.program == program, kept.isBehind == isBehind, kept.row.id == id {
                made[program.key] = kept
                return kept.row
            }
            let row = NetworkProgramRow(ProgramRow(program, of: day, context: context), id: id)
            made[program.key] = WordedProgram(program: program, isBehind: isBehind, row: row)
            worded += 1
            return row
        }
        programs = made
        places = [:]
        identities.keep(turned.programs.map { .program($0.key) })
        let thisMac = ThisMacRow(turned, of: day, context: context).map(NetworkThisMacRow.init)
        let notListed = day.placesNotListed(byProgram: true, context: context)
            + [turned.programsNotListed()].compactMap(\.self)
        return Made(
            card: .byProgram(NetworkPrograms(rows: rows, thisMac: thisMac)),
            fold: NetworkFold(footer: fold.footer, showAll: fold.showAll),
            notListed: notListed.map(\.text),
            worded: worded
        )
    }
}
