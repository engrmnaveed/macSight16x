// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore

/// The facts of one agent's or bot's run that the Agents list words (B6, F3): who, in which project, since when, what
/// is known of whether it is working, when it was last active, what suggests it runs unattended, and how far what it
/// listens on can be reached from.
///
/// A run is one session going on (the lead's ruling Q17 on M2-12): a bot has one. The totals beside it are a value of
/// their own (`ServiceTotals`), made from the same connections Activity reads. Every fact that may not be known is
/// `Observed`, and a word is said only from what is known: "Working" and "Idle" only when idleness is covered (ruling
/// Q23). Times are the caller's, on one clock with the "now" a sentence is given. It holds no `SentenceName`, which is
/// made when a sentence is built, and it is not `Codable`: it is made again from the session's records.
///
/// `init` refuses a subject that is not an agent or a bot, has no session, or runs as another account, a time active
/// below zero, and an idle run last active after its quiet began (`AgentsInputRefusal`).
public struct AgentRun: Sendable, Equatable {
    /// The agent or bot. It has a session, and runs as the person's account.
    public let subject: Subject

    /// Where it works.
    public let project: Project

    /// When it began, or since when Sight has seen it.
    public let start: Start

    /// What is known of whether it is working.
    public let activity: Activity

    /// Its latest activity of a kind Sight covers, or why there is none to give.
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
            if case let .known(length) = active, length < .zero {
                throw .negativeDuration
            }
            if case let .known(moment) = lastActive, moment > since {
                throw .lastActiveAfterIdle
            }
        }
        self.subject = subject
        self.project = project
        self.start = start
        self.activity = activity
        self.lastActive = lastActive
        self.unattended = unattended
        self.exposure = exposure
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

    /// When a run began, on the caller's clock.
    enum Start: Sendable, Hashable {
        /// When it began.
        case began(Date)
        /// When Sight first saw it. It began earlier, at a time Sight does not know.
        case seenSince(Date)
    }

    /// What is known of whether a run is working (`IdleRule`, `SessionIdleness`).
    ///
    /// The caller maps the session's idleness: `.notCovered` to `notCovered`, `.notIdle` to `working`, and
    /// `.idle(since:)` to `idle(since:activeToday:)`.
    enum Activity: Sendable, Hashable {
        /// Idleness is covered, and the run is not idle.
        case working
        /// Idleness is covered, and nothing of a covered kind was seen since `since`, for more than five minutes.
        /// `activeToday` is how long it was active today, or why that is not known; it is never worked out here.
        case idle(since: Date, activeToday: Observed<Duration>)
        /// Idleness is not covered: nothing observed tells a working agent from a waiting one, so neither is said.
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
        hasher.combine(start)
        hasher.combine(activity)
        hasher.combine(lastActive)
        hasher.combine(unattended)
        hasher.combine(exposure)
    }
}

extension AgentRun: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<agent run>"
}
