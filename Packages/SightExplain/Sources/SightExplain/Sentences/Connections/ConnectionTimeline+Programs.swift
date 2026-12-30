// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Whose lines stand in an hour of a long day, said on the hour's own row while it is closed (views.md §12.4): "Claude
/// Code, Codex, OpenClaw, and 25 more".
public extension ConnectionTimeline {
    /// The programs of a set of lines, or `nil` where none can be named: all of up to four, or the first three and how
    /// many more there are.
    ///
    /// - Each is named once, as a line names it (`Subject.actorPhrase`), whatever its sessions and its tools. Two that
    ///   the lines call alike are one here, since the lines do not tell them apart either.
    /// - The agents and the bots come first, then what may be an agent, then the other programs, each by its name;
    ///   last what a line describes and does not name, as a program Sight couldn't identify.
    /// - Another account's program is counted and never named: a line says whose it is, and a list of names cannot.
    static func programs(of subjects: [Subject], context: SentenceContext) -> Sentence? {
        var named: [String: Program] = [:]
        var others: Set<String> = []
        for subject in subjects {
            let program = Program(subject, context)
            if subject.account == .another {
                others.insert(program.text)
            } else if named[program.text].map({ program.rank < $0.rank }) ?? true {
                named[program.text] = program
            }
        }
        let count = named.count + others.count
        let shown = named.values.sorted { $0.comesBefore($1, in: context.formatter.locale) }
            .prefix(count <= mostPrograms && others.isEmpty ? mostPrograms : mostPrograms - 1)
        let names = shown.enumerated().map { place, program in
            program.subject.actorPhrase(atStart: place == 0, tool: nil, context: context)
        }
        guard count > names.count else {
            return JoinPhrase.list(names).map { Sentence(body: $0) }
        }
        let more = context.formatter.count(count - names.count)
        switch names.count {
        case 0: return nil
        case 1: return Sentence(body: RowKey.andMore.text(names[0], more))
        case 2: return Sentence(body: LedgerKey.namesAndMore.text(names[0], names[1], more))
        default: return Sentence(body: JoinPhrase.threeNamesAndMore.text(names[0], names[1], names[2], more))
        }
    }

    /// The most programs a closed hour names.
    private static let mostPrograms = 4
}

/// A program as a closed hour lists it.
private struct Program {
    let subject: Subject
    /// Its name as it reads by itself, which tells it from the others.
    let text: String
    /// What the list goes by: its name as it is drawn, from the first letter or number on, since a quotation mark
    /// around a name would stand before every letter.
    private let order: String
    /// Where its kind stands in the list.
    let rank: Int

    init(_ subject: Subject, _ context: SentenceContext) {
        self.subject = subject
        let phrase = Sentence(body: subject.actorPhrase(atStart: true, tool: nil, context: context))
        text = phrase.text
        order = String(phrase.reading(.styled).text.drop { !$0.isLetter && !$0.isNumber })
        let isNamed = subject.name != .unnamed || subject.shownKind == .system
        rank = switch subject.shownKind {
        case .agent, .bot: 0
        case .possibleAgent: 1
        case .app, .program, .system, .notKnown: subject.acts && isNamed ? 2 : 3
        }
    }

    func comesBefore(_ other: Program, in locale: Locale) -> Bool {
        guard rank == other.rank else { return rank < other.rank }
        let result = order.compare(other.order, options: [.caseInsensitive, .numeric], range: nil, locale: locale)
        return result == .orderedSame ? text < other.text : result == .orderedAscending
    }
}
