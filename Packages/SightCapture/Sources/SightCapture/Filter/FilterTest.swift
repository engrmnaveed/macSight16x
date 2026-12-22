// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A filter's tree made ready to be put to records: each term is a question about one record's facts.
///
/// It is as deep as the filter's tree: at most `FilterLimits.depth` levels of an `or` that holds an `and`, or of a
/// `not`, below the first, and a term, so 35 nodes. Making it and asking it recurse no further.
indirect enum FilterTest: Sendable {
    /// What a term asks of a record.
    typealias Question = @Sendable (any FilterFacts) -> FilterAnswer

    case term(Question)
    case not(FilterTest)
    case all([FilterTest])
    case any([FilterTest])

    init(_ node: FilterNode) {
        self = switch node {
        case let .term(term): .term(Self.question(term))
        case let .not(part): .not(FilterTest(part))
        case let .all(parts): .all(parts.map { FilterTest($0) })
        case let .any(parts): .any(parts.map { FilterTest($0) })
        }
    }

    /// What the filter says of a record. It stops at the first part that settles an `and` or an `or`.
    func answer(for record: any FilterFacts) -> FilterAnswer {
        switch self {
        case let .term(question):
            return question(record)
        case let .not(part):
            return !part.answer(for: record)
        case let .all(parts):
            var answer = FilterAnswer.yes
            for part in parts where answer != .no {
                answer = answer.and(part.answer(for: record))
            }
            return answer
        case let .any(parts):
            var answer = FilterAnswer.no
            for part in parts where answer != .yes {
                answer = answer.or(part.answer(for: record))
            }
            return answer
        }
    }
}

private extension FilterTest {
    // One flat case for each key.
    // swiftlint:disable:next cyclomatic_complexity
    static func question(_ term: FilterTerm) -> Question {
        switch term {
        case let .text(text):
            return plain(FilterTextMatcher(text))
        case let .actor(text):
            return { [matcher = FilterTextMatcher(text)] in $0.actor.answer { $0.answer(matcher.matches) } }
        case let .process(text):
            return { [matcher = FilterTextMatcher(text)] in $0.processName.answer(matcher.matches) }
        case let .session(text):
            return { [matcher = FilterTextMatcher(text)] in $0.session.answer { $0.map(matcher.matches) ?? .no } }
        case let .host(host):
            return { [matcher = FilterHostMatcher(host)] in $0.hostName.answer(matcher.matches) }
        case let .address(prefix):
            return { [matcher = FilterAddressMatcher(prefix)] in
                $0.farAddress.answer { $0?.answer(matcher.matches) ?? .no }
            }
        case let .port(asked):
            return { $0.farPort.answer { $0?.answer { asked.relation.holds($0, asked.value) } ?? .no } }
        case let .pid(asked):
            return { $0.pid.answer { FilterAnswer($0 == asked) } }
        case let .direction(asked):
            return { $0.direction.answer { FilterAnswer($0 == asked) } }
        case let .protocol(asked):
            return { $0.uses(asked).answer { FilterAnswer($0) } }
        case let .length(asked):
            return { record in
                guard case let .packet(length) = record.kind else { return .notKnown }
                return length.answer { FilterAnswer(asked.relation.holds($0, asked.value)) }
            }
        case let .has(key):
            return { FilterAnswer($0.has(key)) }
        case .tls, .verdict, .rule, .sent, .received, .bytes, .duration:
            let question = connectionQuestion(term)
            return { record in
                guard case let .connection(connection) = record.kind else { return .notKnown }
                return question(connection)
            }
        }
    }

    /// The question a term asks about a fact only a connection has. Of any other record it is not known.
    static func connectionQuestion(_ term: FilterTerm) -> @Sendable (FilterConnection) -> FilterAnswer {
        switch term {
        case .tls(.notUsed):
            { $0.tls.answer { FilterAnswer($0 == nil) } }
        case let .tls(.version(asked)):
            // A connection with no TLS has no version, so none compares with it.
            { [version = asked.value.protocolVersion] in
                $0.tls.answer { FilterAnswer($0.map { asked.relation.holds($0, version) } ?? false) }
            }
        case let .verdict(asked):
            { $0.verdict.answer { FilterAnswer(asked.covers($0)) } }
        case let .rule(text):
            { [matcher = FilterTextMatcher(text)] in $0.rule.answer { $0.map(matcher.matches) ?? .no } }
        case let .sent(asked):
            { $0.sent.answer(asked.answer) }
        case let .received(asked):
            { $0.received.answer(asked.answer) }
        case let .bytes(asked):
            { $0.bytes.answer(asked.answer) }
        case let .duration(asked):
            { $0.duration.answer(asked.answer) }
        default:
            { _ in .notKnown }
        }
    }

    /// Plain text: found anywhere in the names of the actor, the process, the session or the other end.
    static func plain(_ matcher: FilterTextMatcher) -> Question {
        { record in
            record.actor.answer { $0.answer(matcher.isFound) }
                .or(record.processName.answer(matcher.isFound))
                .or(record.session.answer { $0.map(matcher.isFound) ?? .no })
                .or(record.hostName.answer(matcher.isFound))
        }
    }
}

private extension FilterActorNames {
    /// What a test says of the actor: yes if any of its names passes.
    func answer(_ test: (ObservedString) -> FilterAnswer) -> FilterAnswer {
        test(shown).or(identifier.map(test) ?? .no)
    }
}

private extension FilterVerdict {
    /// Whether a row that shows `seen` is one this word asks for.
    func covers(_ seen: FilterVerdict) -> Bool {
        seen == self || (self == .stopped && seen == .stoppedByYou)
    }
}
