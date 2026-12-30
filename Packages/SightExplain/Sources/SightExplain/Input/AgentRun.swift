// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore

/// The facts of one agent's or bot's run that the Agents list words (B6, F3): who, in which project, inside which app,
/// since when, what is known of whether it is working, when it was last active, what suggests it runs unattended, and
/// how far what it listens on can be reached from.
///
/// A run is one session going on (the lead's ruling Q17 on M2-12): a bot has one. The totals beside it are a value of
/// their own (`ServiceTotals`), made from the same connections Activity reads. Every fact that may not be known is
/// `Observed`, and a word is said only from what is known: "Working" only of a run something was seen of lately, and
/// "Idle" only where Sight knows that nothing moved. Times are the caller's, on one clock with the "now" a sentence is
/// given. It holds no `SentenceName`, which is made when a sentence is built, and it is not `Codable`: it is made again
/// from the session's records.
///
/// `init` refuses a subject that is not an agent or a bot, has no session, or runs as another account; a time active
/// below zero, longer than a day, or longer than the run had run when its quiet began; and an idle run last active
/// after its quiet began (`AgentsInputRefusal`).
///
/// **For the pieces that build one** (the lead's ruling F9 on the review): `start` and `lastActive` are on the
/// stream's clock, the one `IdleRule` reads, and so is the "now" a sentence is given. Dates that go through the store
/// and back may no longer be exactly equal; the state line then reads "at least", which is the safe direction.
///
/// A program the person called an agent or a bot (C5's answer) is a run like any other: the session engine gives it a
/// session (actors-and-agents §5).
public struct AgentRun: Sendable, Equatable {
    /// The agent or bot. It has a session, and runs as the person's account.
    public let subject: Subject

    /// Where it works.
    public let project: Project

    /// What it runs inside.
    public let host: Host

    /// When it began, or since when Sight has seen it: `began` with the session's first sighting only when that
    /// sighting is its start (`AgentSession.firstSeenIsStart`), and `seenSince` with it otherwise. Never the start time
    /// in the process key (`AgentSession.rootStarted`), which is the kernel's wall clock and for display only.
    public let start: Start

    /// What is known of whether it is working.
    public let activity: Activity

    /// Its latest activity of a kind Sight covers, or why there is none to give. It must be the same moment the idle
    /// rule read: the latest moment the session's `SessionActivity` held when its idleness was worked out. A moment
    /// merged in afterwards, such as a connection's (M2-07), can fall after an idle run's quiet began, and the run is
    /// then refused (`lastActiveAfterIdle`); merge before working out the idleness. It is not known while idleness is
    /// not covered, a working run's included, so "Last active" is not said then (the lead's ruling F1 on the review).
    public let lastActive: Observed<Date>

    /// What suggests that it runs unattended, as the session engine works it out, or `nil` when the registry said
    /// nothing about its agent (`AgentSession.unattended(at:)`). No word of the list reads it yet.
    public let unattended: UnattendedEvidence?

    /// How far the widest of what it listens on can be reached from, or why that is not known: `notCovered` while no
    /// source reports listeners (M2-18).
    public let exposure: Observed<Reach>

    /// Makes a run, or refuses parts that cannot be right.
    public init(
        subject: Subject,
        project: Project,
        host: Host = .notKnown,
        start: Start,
        activity: Activity,
        lastActive: Observed<Date> = .unknown(.notCovered),
        unattended: UnattendedEvidence? = nil,
        exposure: Observed<Reach> = .unknown(.notCovered)
    ) throws(AgentsInputRefusal) {
        guard subject.kind == .agent || subject.kind == .bot else { throw .notAnAgentOrBot }
        guard subject.session != nil else { throw .subjectHasNoSession }
        guard subject.account == .person else { throw .anotherAccount }
        if case let .idle(since, active) = activity {
            if case let .known(length) = active.value {
                try Self.check(active: length, since: since, start: start)
            }
            if case let .known(moment) = lastActive, moment > since {
                throw .lastActiveAfterIdle
            }
        }
        self.subject = subject
        self.project = project
        self.host = host
        self.start = start
        self.activity = activity
        self.lastActive = lastActive
        self.unattended = unattended
        self.exposure = exposure
    }

    /// The longest a run can have been active in one day.
    static let longestDay: Double = 24 * 60 * 60

    /// Refuses a time active today below zero, longer than a day, or longer than the run had run when its quiet began
    /// (known only when the run's start is). Compared in seconds, so no length is made from a date that cannot be
    /// right.
    private static func check(active: Duration, since: Date, start: Start) throws(AgentsInputRefusal) {
        guard active >= .zero else { throw .negativeDuration }
        let seconds = Double(active.components.seconds) + Double(active.components.attoseconds) / 1e18
        guard seconds <= longestDay else { throw .activeLongerThanPossible }
        if case let .began(began) = start {
            let ran = since.timeIntervalSince(began)
            guard !ran.isFinite || seconds <= max(ran, 0) else { throw .activeLongerThanPossible }
        }
    }
}

public extension AgentRun {
    /// Where a run works, as the person sees a project (`ProjectNaming`): the folder's name alone, with one parent
    /// folder when two projects shown together have names that collide.
    enum Project: Sendable, Hashable {
        /// A folder of this name, as observed, with the parent `ProjectNaming` adds when names collide, or `nil`.
        case named(ObservedString, parent: Parent?)
        /// It works in no project: its first folder was one that is never a project, such as a home folder.
        case none
        /// Where it works cannot be read.
        case notKnown
    }

    /// The one parent folder shown beside a project whose name collides with another's (`ProjectLabel.parent`).
    enum Parent: Sendable, Hashable {
        /// A folder of this name, as observed.
        case named(ObservedString)
        /// A home folder, never named by its account (`ProjectParent.homeFolder`).
        case homeFolder
    }

    /// What a run runs inside, for orientation only: the nearest app above it when it was found, or with none the
    /// outermost program, for as long as that still runs (`HostApp`, `AgentSession.hostHasExited`). An observed name is
    /// a folder's or a file's, and anybody can give a folder an app's name.
    enum Host: Sendable, Hashable {
        /// An app that was recognized, by its entry in the registry: it has the entry's name, as it has in its own row.
        /// The session engine recognizes no app yet, so only the sample day has one.
        case recognized(RegistryEntry)
        /// An app of this name, as observed: a terminal, an editor, or an app that starts agents.
        case app(ObservedString)
        /// A program of this name, as observed, with no app above it, such as a terminal multiplexer.
        case program(ObservedString)
        /// It runs inside nothing: the system started it, or what it was started from has exited.
        case none
        /// What it runs inside, or what that is called, cannot be told.
        case notKnown

        /// An app by the name it has in its own row.
        public static func app(named name: Subject.Name) -> Host {
            switch name {
            case let .registered(entry): .recognized(entry)
            case let .observed(name): .app(name)
            case .unnamed: .notKnown
            }
        }
    }

    /// When a run began, on the caller's clock.
    enum Start: Sendable, Hashable {
        /// When it began.
        case began(Date)
        /// When Sight first saw it. It began earlier, at a time Sight does not know.
        case seenSince(Date)

        /// Whether the run was going before `moment`, such as the day's start: the totals of the day are then of a part
        /// of it, which its row and its page both say. One first seen already running at that very moment was.
        func isBefore(_ moment: Date) -> Bool {
            switch self {
            case let .began(date): date < moment
            case let .seenSince(date): date <= moment
            }
        }
    }

    /// What is known of whether a run is working (`IdleRule`, `SessionIdleness`).
    ///
    /// `OngoingSession.run` works it out: `.idle(since:)` is `idle(since:activeToday:)`, and any other idleness is
    /// `working` when something of the run was seen in the last five minutes and `notCovered` when nothing was.
    enum Activity: Sendable, Equatable {
        /// Something of it was seen in the last five minutes.
        case working
        /// Idleness is covered, and nothing of a covered kind was seen since `since`, for more than five minutes.
        /// `activeToday` is how long it was active today, as a figure: exact, a lower bound (sampled), or not known; it
        /// is never worked out here (the lead's ruling F6 on the review).
        case idle(since: Date, activeToday: Figure<Duration>)
        /// Neither can be told: nothing was seen lately, and Sight does not know that nothing moved.
        case notCovered
    }

    /// How far what a run listens on can be reached from: the widest of its listeners.
    enum Reach: Sendable, Hashable, CaseIterable {
        /// It listens on nothing.
        case none
        /// Only this Mac can reach what it listens on.
        case thisMacOnly
        /// It listens, and how far it can be reached from is not known for at least one listener.
        case notKnown
        /// Any device on the person's network can reach what it listens on.
        case anyDeviceOnYourNetwork

        /// The widest reach of `listeners`, the exposures of one run: any device on the network if one is known to be
        /// reachable from it, then not known if one's reach is not known, then this Mac only; `none` for no listener.
        public init(widestOf listeners: [Exposure]) {
            let reaches = listeners.map(\.reach)
            if reaches.contains(.known(.anyDeviceOnYourNetwork)) {
                self = .anyDeviceOnYourNetwork
            } else if reaches.contains(where: { !$0.isKnown }) {
                self = .notKnown
            } else if reaches.isEmpty {
                self = .none
            } else {
                self = .thisMacOnly
            }
        }
    }
}

extension AgentRun: Hashable {
    /// Hashes what tells runs apart. `Subject` is not `Hashable`, so its identity, kind and account stand for it; two
    /// equal runs hash alike, since `==` compares the whole subject.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(subject.id)
        hasher.combine(subject.session)
        hasher.combine(subject.kind)
        hasher.combine(subject.account)
        hasher.combine(project)
        hasher.combine(host)
        hasher.combine(start)
        hasher.combine(activity)
        hasher.combine(lastActive)
        hasher.combine(unattended)
        hasher.combine(exposure)
    }
}

extension AgentRun.Activity: Hashable {
    /// Hashes the case, the moment the quiet began and the time active today's value and coverage, which is all `==`
    /// compares (`Figure` is not `Hashable`).
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .working:
            hasher.combine(0)
        case let .idle(since, activeToday):
            hasher.combine(1)
            hasher.combine(since)
            hasher.combine(activeToday.value)
            hasher.combine(activeToday.coverage)
        case .notCovered:
            hasher.combine(2)
        }
    }
}

extension AgentRun: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agent run>"
}
