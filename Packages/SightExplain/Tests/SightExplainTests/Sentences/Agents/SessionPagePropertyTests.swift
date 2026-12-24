// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A session's page held to a plain reading of its ledger, over the ledger's own generated days (`GeneratedDay`):
/// the order of the rows, which are out of sight, what each says, and what is counted above them.
///
/// It names the seed of the first day that fails. The environment variables that choose the days are
/// `BurstGrouperPropertyTests`'.
struct SessionPagePropertyTests {
    /// A generated session with a connection in it: its inputs, whose it is, and its ledger.
    struct Generated {
        let seed: UInt64
        let inputs: [BurstGrouper.Input]
        let subject: Subject
        let life: LedgerScope.Life
        let day: LedgerDay
    }

    /// Every session of every generated day that has a connection, within the day's own small limits or those given,
    /// and as another kind of day has it where one is given.
    static func sessions(limits: DestinationLedger.Limits? = nil, as kind: Kind = .told) throws -> [Generated] {
        try (0 ..< BurstGrouperPropertyTests.count).flatMap { offset in
            let seed = BurstGrouperPropertyTests.firstSeed &+ UInt64(offset)
            let generated = try GeneratedDay(seed: seed)
            let inputs = try generated.calls.flatMap(\.self).map(kind.input)
            var subjects: [SessionID: Subject] = [:]
            for case let .connection(record) in inputs {
                if let session = record.subject.session {
                    subjects[session] = record.subject
                }
            }
            return generated.scopes.compactMap { scope -> Generated? in
                guard case let .session(session, _, _, life) = scope, let subject = subjects[session]
                else { return nil }
                let day = Ledgers.day(
                    inputs,
                    start: generated.start,
                    scope: scope,
                    limits: limits ?? generated.limits
                )
                guard !day.entries.isEmpty else { return nil }
                return Generated(seed: seed, inputs: inputs, subject: subject, life: life, day: day)
            }
        }
    }

    /// The number the page orders a place by: what was sent where that is all the card says, and both ways otherwise.
    static func size(_ entry: LedgerEntry) -> UInt64? {
        let isRecognized = switch entry.destination.naming {
        case .service, .thisMac, .notKept: true
        case .host, .address: false
        }
        return number(isRecognized ? entry.bytes.total : entry.bytes.sent)
    }

    static func number(_ amount: LedgerAmount) -> UInt64? {
        switch amount {
        case let .exact(bytes), let .atLeast(bytes): bytes
        case .notKnown: nil
        }
    }

    /// Whether the policy did anything to the place but let it through: a hold that waits or stopped it, a stop, or a
    /// note.
    static func standsOut(_ status: VerdictWord) -> Bool {
        ![.inScope, .allowed, .notDecided, .notAConnection].contains(status)
    }

    // MARK: The rows

    @Test func `the rows are every place once, by group and then by size, and the calm small ones are out of sight`(
    ) throws {
        var (folds, crowded) = (0, 0)
        for session in try Self.sessions() {
            let fold = SessionFold(session.day, knowing: .everything, context: Sessions.context)
            let rows = fold.all.map { SessionPlaceRow($0, context: Sessions.context) }
            let seed = "seed \(session.seed)"
            #expect(Set(rows.map(\.place)) == Set(session.day.entries.map(\.place)), "\(seed)")
            #expect(rows.count == session.day.entries.count, "\(seed)")

            let groups = rows.compactMap { SessionGroup.allCases.firstIndex(of: $0.group) }
            #expect(groups.count == rows.count && groups == groups.sorted(), "\(seed): the groups are out of order")
            for (one, next) in zip(fold.all, fold.all.dropFirst()) where SessionGroup(one) == SessionGroup(next) {
                // One that is not known comes last, and of those the one with the most connections first.
                let isInOrder = switch (Self.size(one), Self.size(next)) {
                case let (mine?, other?): mine >= other
                case (nil, .some): false
                case (.some, nil): true
                case (nil, nil): one.connections.number >= next.connections.number
                }
                #expect(isInOrder, "\(seed): a smaller place stands before a larger one")
            }

            let hidden = fold.all.filter { fold.folded.contains($0.place) }
            let stays = fold.all.filter { entry in
                Self.standsOut(VerdictWord(entry)) || entry.destination.naming == .notKept
            }
            #expect(fold.shown.count == min(rows.count, max(SessionFold.rows, stays.count)), "\(seed)")
            #expect(Set(stays.map(\.place)).isDisjoint(with: fold.folded), "\(seed): what stands out is out of sight")
            let calmest = fold.shown.filter { entry in !stays.contains(entry) }.map { Self.size($0) ?? 0 }.min()
            #expect(hidden.allSatisfy { (Self.size($0) ?? 0) <= calmest ?? .max }, "\(seed): a larger one is hidden")

            // The line counts the rows it stands for, and says of them what each of their rows says.
            let count = Sessions.context.formatter.count(hidden.count)
            #expect((fold.line == nil) == hidden.isEmpty, "\(seed)")
            #expect(fold.line?.text.hasPrefix("\(count) more") ?? true, "\(seed)")
            #expect(
                (fold.line?.text.contains("in scope") ?? false)
                    == (!hidden.isEmpty && hidden.allSatisfy { VerdictWord($0) == .inScope }),
                "\(seed)"
            )
            folds += hidden.isEmpty ? 0 : 1
            crowded += stays.count > SessionFold.rows ? 1 : 0
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(folds > 0 && crowded > 0, "no session folds, or none has more that stand out than fit")
        }
    }

    /// Never "at least 0 bytes", never nothing of what is not known, and the direction it names is the one it counts.
    @Test func `every row's amount says what its place's ledger does`() throws {
        var kinds: Set<SessionAmount.Kind> = []
        for session in try Self.sessions() {
            for entry in session.day.entries {
                let row = SessionPlaceRow(entry, context: Sessions.context)
                let (sent, received) = (entry.bytes.sent, entry.bytes.received)
                let isSentAlone = Self.sentAlone(entry, row.status)
                let isSent = isSentAlone || (Self.number(sent) ?? 0) > (Self.number(received) ?? 0)
                let amount = isSent ? sent : received
                let bytes = Self.number(amount) ?? 0
                let words = row.amount.text
                kinds.insert(row.amount.kind)
                let seed = "seed \(session.seed): \(words)"
                switch row.amount.kind {
                case .nothing:
                    #expect(sent == .exact(0) && (isSentAlone || received == .exact(0)), "\(seed)")
                    #expect(words.hasPrefix("nothing was sent"), "\(seed)")
                case .notKnown:
                    #expect(bytes == 0 || bytes > UInt64(Int64.max), "\(seed)")
                    #expect(words == "not known", "\(seed)")
                case .exact, .atLeast:
                    let size = Sessions.context.formatter.byteSize(Int64(bytes))
                    let least = row.amount.kind == .atLeast ? "at least " : ""
                    #expect(amount == (least.isEmpty ? .exact(bytes) : .atLeast(bytes)) && bytes > 0, "\(seed)")
                    #expect(words == "\(isSent ? "sent" : "received") \(least)\(size)", "\(seed)")
                }
            }
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(kinds == Set(SessionAmount.Kind.allCases), "never reached: some kind of amount")
        }
    }

    /// Whether the page says only what was sent to a place: one Sight does not recognize, or one held or stopped.
    static func sentAlone(_ entry: LedgerEntry, _ status: VerdictWord) -> Bool {
        let isUnrecognized = switch entry.destination.naming {
        case .host, .address: true
        case .service, .thisMac, .notKept: false
        }
        return isUnrecognized || [.held, .heldAnswerNotKnown, .stopped, .stoppedByYou].contains(status)
    }

    // MARK: What is not kept

    /// A connection the final answer gave to a session late: first written with its maker not known and its place not
    /// kept, then as the session's, its place still not kept. The generated session has any number of them beside
    /// services, and a listed browser may have made some.
    @Test func `connections found late are said by how many they were, and are never counted as services`() throws {
        for seed in 0 ..< UInt64(max(100, BurstGrouperPropertyTests.count)) {
            var random = SplitMix(seed: seed)
            let services = Int.random(in: 0 ... 12, using: &random)
            let late = Int.random(in: 1 ... 5, using: &random)
            var inputs: [BurstGrouper.Input] = []
            for number in 0 ..< services {
                let received = UInt64.random(in: 0 ... 9000, using: &random)
                try inputs.append(Sessions.service("S\(number)", received: received).input)
            }
            for _ in 0 ..< late {
                let final = try Sessions.record(Bool.random(using: &random) ? .notKept : .ofBrowser)
                let first = try final.with { $0.subject = try Actors.app("unknown") }.open(at: 12)
                try inputs += [first.input, final.input]
            }
            let life = LedgerScope.Life(start: .began(Clock.at(0)))
            let subject = try Sessions.claudeCode()
            let day = Ledgers.day(inputs, scope: LedgerScope(subject, life: life))

            let fold = SessionFold(day, knowing: .everything, context: Sessions.context)
            let rows = fold.shown.map { SessionPlaceRow($0, context: Sessions.context) }
            let notKept = try #require(rows.first { $0.place.isNotKept }, "seed \(seed): the row is out of sight")
            let addresses = late == 1 ? "the address of 1 connection" : "the addresses of \(late) connections"
            #expect(notKept.words[2] == "Sight couldn't keep \(addresses).")
            #expect(rows.count { $0.place.isNotKept } == 1)

            let summary = try SessionSummary(
                day, of: subject, commands: Figure(notKnown: .notCovered), knowing: .everything
            )
            let text = SessionPageWordsTests.words(summary)
            let list = ActorsToday(inputs).totals(of: subject, during: life)
            let row = list.flatMap { Sentence.serviceTotals($0, context: Sessions.context)?.text }
            let counted = switch services {
            case 0: "\(late) connection\(late == 1 ? "" : "s")"
            case 1: "At least 1 service"
            default: "At least \(services) services"
            }
            #expect(text[1].hasPrefix(counted) && text[2] == counted, "seed \(seed): \(text)")
            #expect(row?.hasPrefix(counted) == true, "seed \(seed): the Agents list says \(row ?? "nothing")")
            #expect(text[0].contains("service") == (services > 0), "seed \(seed): \(text[0])")
            #expect((rows.flatMap(\.words) + text).allSatisfy { !$0.lowercased().contains("browser") })
        }
    }

    // MARK: What is counted above the rows

    static func isNew(_ entry: LedgerEntry) -> Bool {
        if case .first = entry.kept?.firstContact.forActor {
            true
        } else {
            false
        }
    }

    static func isAddress(_ entry: LedgerEntry) -> Bool {
        if case .address = entry.destination.naming {
            true
        } else {
            false
        }
    }

    /// The figures are exact only when nothing was missed, every place is listed and each is kept.
    @Test func `the page counts the rows under it, whole only when every one is there`() throws {
        var (whole, least) = (0, 0)
        for session in try Self.sessions() {
            let summary = try SessionSummary(
                session.day, of: session.subject, commands: Figure(exactly: 0), knowing: .everything
            )
            let namings = session.day.entries.map(\.destination.naming)
            let addresses = session.day.entries.count(where: Self.isAddress)
            let services = namings.count { $0 != .notKept } - addresses
            let seed = "seed \(session.seed)"
            guard services + addresses > 0 else {
                let connections = session.day.entries.reduce(0) { $0 + $1.connections.number }
                #expect(!summary.services.value.isKnown && !summary.addresses.value.isKnown, "\(seed)")
                #expect(summary.connections?.value == .known(connections), "\(seed)")
                continue
            }
            #expect(summary.connections == nil, "\(seed)")
            #expect(summary.services.value == .known(services), "\(seed)")
            #expect(summary.addresses.value == .known(addresses), "\(seed)")
            let isWhole = session.day.coverage.countsEveryConnection && session.day.rest.isEmpty
                && !namings.contains(.notKept)
            #expect((summary.services.coverage == .exact) == isWhole, "\(seed)")
            #expect((summary.addresses.coverage == .exact) == isWhole, "\(seed)")
            if case let .known(new) = summary.newServices.value {
                #expect(new == session.day.entries.count { Self.isNew($0) && !Self.isAddress($0) }, "\(seed)")
                #expect(summary.newServices.coverage != .exact || isWhole, "\(seed)")
            }
            let start = session.life.start.firstSeen
            #expect((start < session.day.start) == (summary.period == .today) || start == session.day.start, "\(seed)")
            whole += isWhole ? 1 : 0
            least += isWhole ? 0 : 1
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(whole > 0 && least > 0, "the sessions reach only one of a whole count and a lower bound")
        }
    }
}

/// The fold over many calm places, which the ledger's generated days rarely have in more groups than one.
extension SessionPagePropertyTests {
    /// Up to twenty services of four categories, all in scope, with sizes that often repeat.
    @Test func `of many calm places the largest are in sight, whatever their group`() throws {
        let categories: [CategoryKey] = [.modelProviders, .codeHosting, .messaging, .analytics]
        for seed in 0 ..< UInt64(max(100, BurstGrouperPropertyTests.count)) {
            var random = SplitMix(seed: seed)
            let records = try (0 ..< Int.random(in: 1 ... 20, using: &random)).map { number in
                let category = try #require(categories.randomElement(using: &random))
                let place = try LedgerWords.service("s\(number)", "S\(number)", owner: nil, category: category)
                return try Sessions.record(place, sent: 0, received: .random(in: 1 ... 12, using: &random))
            }
            let fold = try SessionFold(Sessions.day(records), knowing: .everything, context: Sessions.context)
            let largest = fold.all.compactMap(Self.size).sorted(by: >).prefix(SessionFold.rows)
            #expect(fold.shown.compactMap(Self.size).sorted(by: >) == Array(largest), "seed \(seed)")
            let hidden = records.count - largest.count
            let line = hidden == 0 ? nil : hidden == 1 ? "1 more, in scope." : "\(hidden) more, all in scope."
            #expect(fold.line?.text == line, "seed \(seed)")
        }
    }
}

/// The page beside the Agents list it opens from.
extension SessionPagePropertyTests {
    /// The inputs as the Agents list is given them, which begin with the day: every connection but those over before
    /// it, each with all its records.
    static func inputsOfTheDay(_ inputs: [BurstGrouper.Input], start: Date) -> [BurstGrouper.Input] {
        var ofTheDay: Set<ConnectionID> = []
        for case let .connection(record) in inputs {
            if record.end == nil || record.moment >= start {
                ofTheDay.insert(record.id)
            }
            if record.end != nil, record.moment < start {
                ofTheDay.remove(record.id)
            }
        }
        return inputs.filter { input in
            guard case let .connection(record) = input else { return true }
            return ofTheDay.contains(record.id)
        }
    }

    /// Whether a connection of the session was open before the day, and whether one of those was then a first contact.
    static func beforeTheDay(_ session: Generated, _ inputs: [BurstGrouper.Input]) -> (isOpen: Bool, isNew: Bool) {
        var (isOpen, isNew) = (false, false)
        for case let .connection(record) in inputs where record.firstSeen < session.day.start {
            guard BurstKey.Subject(record.subject) == BurstKey.Subject(session.subject) else { continue }
            isOpen = true
            isNew = isNew || record.firstContact.forActor == .known(true)
        }
        return (isOpen, isNew)
    }

    /// The page opened from a row of the Agents list says of the session what the row did, figure by figure and as
    /// surely, within the ledger's limits. So it is for a session that ran over midnight too: both are of today's part
    /// of it, and each says so. And so it is on every kind of day: where no name can be known, a port of this Mac is a
    /// service in neither.
    @Test(arguments: Kind.allCases)
    func `the page and the session's row in the Agents list say the same figures`(_ kind: Kind) throws {
        var (compared, open, new, parts, withNames) = (0, 0, 0, 0, 0)
        for session in try Self.sessions(limits: .standard, as: kind) {
            let start = session.day.start
            let inputs = Self.inputsOfTheDay(session.inputs, start: start)
            let today = ActorsToday(inputs, dayStart: start, connections: kind.sources, at: start)
            let row = try #require(today.totals(of: session.subject, during: session.life), "seed \(session.seed)")
            let knowledge = kind.sources.knowledge(of: session.day)
            let page = try SessionSummary(
                session.day, of: session.subject, commands: Figure(exactly: 0), knowing: knowledge
            )
            withNames += knowledge.names ? 1 : 0
            let seed = "seed \(session.seed)"
            #expect(page.services == row.services, "\(seed)")
            #expect(page.newServices == row.newServices, "\(seed)")
            #expect(page.addresses == row.addresses, "\(seed)")
            #expect(page.connections == row.connections, "\(seed)")
            #expect(page.sent == row.sent, "\(seed)")

            let isPart = page.period == .today
            #expect(row.isTodaysPart == isPart, "\(seed)")
            let words = Sentence.serviceTotals(row, context: Sessions.context)?.text
            #expect(words?.hasPrefix("Today: ") ?? isPart == isPart, "\(seed): \(words ?? "nothing")")

            let before = Self.beforeTheDay(session, inputs)
            compared += 1
            open += before.isOpen ? 1 : 0
            new += before.isNew ? 1 : 0
            parts += isPart ? 1 : 0
        }
        if BurstGrouperPropertyTests.count >= 100 {
            #expect(open > 0 && open < compared, "no session has a connection from before the day, or each has")
            #expect((new > 0) == [.told, .halfTold].contains(kind), "\(new) of those were first contacts")
            #expect(parts > 0 && parts < compared, "every session is of today alone, or none is")
            switch kind {
            case .told, .lookedSoFar: #expect(withNames == compared)
            case .looked: #expect(withNames == 0)
            case .halfTold: #expect(withNames > 0 && withNames < compared)
            }
        }
    }

    /// An agent left running overnight: one service first contacted yesterday, its connection still open, and one
    /// contacted today that is not new.
    @Test func `a session that ran over midnight says of today the same in its row and on its page`() throws {
        let known = try Record.contact(forActor: .known(false), forMac: .known(false))
        let old = try Sessions.service("GitHub").with {
            $0.firstSeen = -50
            $0.firstContact = try Record.contact(forActor: .known(true), forMac: .known(true))
        }
        let records = try [
            old.open(at: 0).with { $0.bytes = Record.carrying(100, 200) },
            old.open(at: 90).with { $0.bytes = Record.carrying(140, 500) },
            Sessions.service("npm").with { $0.firstContact = known },
        ]
        let start = AgentRun.Start.began(Clock.at(-60))
        let page = try SessionPageWordsTests.words(Sessions.summary(records, start: start))
        #expect(page == [
            "Today in this session Claude Code talked to 2 services, sent 140 bytes, and received 500 bytes.",
            "2 services, grouped by what they are", "2 services",
        ])
        let totals = try ActorsToday(records.map { try $0.input })
            .totals(of: Sessions.claudeCode(), during: LedgerScope.Life(start: start))
        let row = try #require(totals)
        #expect(Sentence.serviceTotals(row, context: Sessions.context)?.text == "Today: 2 services · sent 140 bytes")
        #expect(Sentence.sentToday(row, context: Sessions.context)?.text == "sent 140 bytes today")
    }
}
