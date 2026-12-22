// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

// The rule for possible agents written out plainly, apart from the product's code, and random activities to hold the
// two together (`PossibleAgentPropertyTests`). Its thresholds are written as numbers on purpose.

/// The rule as docs/engineering/actors-and-agents.md §5 states it: every window is tried, and nothing is quick.
enum PossibleAgentReference {
    /// The finding without what a proposal lists.
    enum Answer: Hashable {
        case proposed
        case notProposed(PossibleAgentFinding.NotProposed)
        case notKnown(PossibleAgentFinding.MissingFact)

        init(_ finding: PossibleAgentFinding) {
            switch finding {
            case .possibleAgent: self = .proposed
            case let .notProposed(reason): self = .notProposed(reason)
            case let .notKnown(fact): self = .notKnown(fact)
            }
        }
    }

    static func answer(for activity: ProgramActivity) -> Answer {
        neverJudged(activity).map(Answer.notProposed) ?? missing(activity).map(Answer.notKnown) ?? evidence(activity)
    }

    private static func neverJudged(_ activity: ProgramActivity) -> PossibleAgentFinding.NotProposed? {
        let signing: SigningIdentity? = if case let .known(value) = activity.candidate.signing {
            value
        } else {
            nil
        }
        let answer: ProcessAnswer? = if case let .answered(value) = activity.attribution {
            value
        } else {
            nil
        }
        let reasons: [(Bool, PossibleAgentFinding.NotProposed)] = [
            (activity.isAnotherPersons == .known(true), .anotherPersons),
            (activity.isBrowser == .known(true), .browser),
            (signing?.isPlatformBinary == true, .partOfMacOS),
            (answer?.attribution.session != nil, .inASession),
            (activity.isInRegistry == .known(true), .inTheRegistry),
        ]
        return reasons.first(where: \.0)?.1
    }

    private static func missing(_ activity: ProgramActivity) -> PossibleAgentFinding.MissingFact? {
        var inNoSession = false
        if case let .answered(answer) = activity.attribution {
            inNoSession = !answer.mayHaveLostSession && answer.attribution.walkEnd == .launchd
        }
        let facts: [(Bool, PossibleAgentFinding.MissingFact)] = [
            (activity.isAnotherPersons.isKnown, .person),
            (activity.isBrowser.isKnown, .browser),
            (activity.candidate.signing.isKnown, .signer),
            (inNoSession, .session),
            (activity.isInRegistry.isKnown, .registry),
            (path(activity.candidate) != nil, .program),
            (activity.contacts.isKnown, .modelProviders),
        ]
        return facts.first { !$0.0 }?.1
    }

    private static func path(_ process: ObservedProcess) -> String? {
        guard case let .known(path) = process.executablePath, !path.isTruncated else { return nil }
        return path.untrusted
    }

    /// Whether a process does the candidate's own work.
    static func isOwn(_ key: ProcessKey, in activity: ProgramActivity) -> Bool {
        if key == activity.candidate.key {
            return true
        }
        guard let candidatePath = path(activity.candidate), candidatePath.hasPrefix(PossibleAgentWorld.appFolder),
              let name = candidatePath.split(separator: "/").last, name != "node",
              !activity.inAgentsSessions.contains(key)
        else { return false }
        return activity.below.contains {
            $0.key == key && path($0)?.hasPrefix(PossibleAgentWorld.appFolder) == true
        }
    }

    /// The candidate's own contacts, from when it ran the program it runs now.
    static func ownContacts(_ activity: ProgramActivity) -> [ModelProviderContact] {
        guard case let .known(contacts) = activity.contacts else { return [] }
        return contacts.filter { isOwn($0.process, in: activity) && $0.lastSeen >= activity.runsProgramSince }
    }

    /// The programs it started, by path and first sighting.
    static func starts(_ activity: ProgramActivity) -> [(path: String, seen: Date)] {
        var found: [(path: String, seen: Date)] = []
        for process in activity.below where !isOwn(process.key, in: activity) {
            guard case let .known(parent) = process.parent, isOwn(parent, in: activity), let program = path(process),
                  program != path(activity.candidate) else { continue }
            if process.firstSeen >= activity.runsProgramSince {
                found.append((program, process.firstSeen))
            }
        }
        return found
    }

    private static func evidence(_ activity: ProgramActivity) -> Answer {
        let contacts = ownContacts(activity)
        guard !contacts.isEmpty else { return .notProposed(.noProviderSeen) }
        let starts = starts(activity)
        // The windows that hold a given set begin somewhere between two of these moments, both ends included.
        let moments = contacts.flatMap { [$0.firstSeen, $0.lastSeen] } + starts
            .map(\.seen) + [activity.runsProgramSince]
        for from in moments + moments.map({ $0.addingTimeInterval(-600) }) {
            let to = from.addingTimeInterval(600)
            guard contacts.contains(where: { contact in
                max(contact.firstSeen, activity.runsProgramSince) <= to && contact.lastSeen >= from
            }) else { continue }
            let programs = Set(starts.filter { $0.seen >= from && $0.seen <= to }.map(\.path))
            if programs.count >= 3 || programs.contains("/bin/zsh") {
                return .proposed
            }
        }
        return .notProposed(.tooFewToolsSeen)
    }
}

/// Random activities, small enough that every kind of answer is common. Times are whole seconds, many of them exactly
/// ten minutes apart or one second more or less.
struct PossibleAgentWorld {
    static let appFolder = "/Applications/Example Chat.app/"

    static let candidates: [EngineProgram] = [
        .helper, .helper, .chat, .chat, .chat, .node, .python,
        signed("/Applications/Example Chat.app/Contents/Resources/bin/node"),
    ]
    static let programs: [EngineProgram] = [
        .helper, .chat, .chatHelper("Example One"), .chatHelper("Example Two"), .node, .python, .git, .git, .search,
        .build, .shell, .curl, .unreadable, signed("/opt/" + String(repeating: "a", count: ObservedString.byteLimit)),
    ]

    private static func signed(_ path: String) -> EngineProgram {
        .signed(path, "com.example.program", team: "EXAMPLETM9")
    }

    var random: SeededGenerator

    init(seed: UInt64) {
        random = SeededGenerator(state: seed)
    }

    mutating func moment() -> Double {
        let near = [0.0, 1, 299, 300, 301, 599, 600, 601, 900, 1200, 1201, 1800][random.below(12)]
        return random.below(3) == 0 ? Double(random.below(2400)) : near
    }

    /// Whether a rare thing happens: about once in `every`.
    mutating func rarely(_ every: Int) -> Bool {
        random.below(every) == 0
    }

    mutating func fact(_ every: Int) -> Observed<Bool> {
        rarely(every) ? .unknown(.notReported) : .known(rarely(every))
    }

    mutating func activity() -> ProgramActivity {
        let count = random.below(12)
        var below: [ObservedProcess] = []
        for index in 0 ..< count {
            let pid = Int32(200 + index)
            // Most are the candidate's children; some are a child of another, and some name no parent.
            let others = below.map(\.key.pid)
            let parent: Int32? = rarely(12) ? nil :
                (!others.isEmpty && random.below(3) == 0 ? others[random.below(others.count)] : 100)
            let program = Self.programs[random.below(Self.programs.count)]
            below.append(PossibleAgentFixture.process(pid, program, parent: parent, at: moment()))
        }
        let makers = [100, 100, 100] + below.map(\.key.pid) + [999]
        let contacts = (0 ..< random.below(6)).map { _ in
            let from = moment()
            return PossibleAgentFixture.contact(
                of: rarely(3) ? PossibleAgentFixture.candidate : makers[random.below(makers.count)],
                ModelProviderKey(rawValue: "service-\(random.below(2))"),
                rarely(2) ? .address : .boundName,
                from: from,
                to: from + (rarely(3) ? Double(random.below(1500)) : 0)
            )
        }
        var activity = PossibleAgentFixture.activity(
            Self.candidates[random.below(Self.candidates.count)],
            below: below,
            contacts: contacts,
            since: rarely(4) ? moment() : 0
        )
        activity.inAgentsSessions = Set(below.map(\.key).filter { _ in rarely(6) })
        spoil(&activity)
        return activity
    }

    /// Makes some facts say the program is never judged, or go missing.
    private mutating func spoil(_ activity: inout ProgramActivity) {
        activity.isAnotherPersons = fact(40)
        activity.isBrowser = fact(40)
        activity.isInRegistry = fact(40)
        switch random.below(60) {
        case 0: activity.candidate.signing = .unknown(.notReported)
        case 1: activity.candidate.signing = EngineProgram.shell.signing
        case 2: activity.candidate.executablePath = .unknown(.notReported)
        case 3: activity.contacts = .unknown(.notCovered)
        case 4: activity.attribution = .notYetSeen
        case 5: activity.attribution = PossibleAgentFixture.answer(mayHaveLostSession: true)
        case 6: activity.attribution = PossibleAgentFixture.answer(walkEnd: .parentGone)
        case 7: activity.attribution = PossibleAgentFixture.answer(.session(SessionFixture.root(pid: 90)))
        default: break
        }
    }
}
