// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The project of one session: its root's first known working directory, fixed for the session's life.
///
/// A later change of directory is counted and never followed, so a program that changes directory cannot move its
/// session into a project with a wider scope. The first known directory fixes the project even when it is no project
/// (`/`, the home folder) or cannot be used: a session that began in the home folder has no project, however far its
/// agent goes afterwards. That is less than the person may expect and never more.
///
/// A directory the provider did not give is not "known" and fixes nothing: the finding only says why, until a known
/// one comes.
///
/// **What the engine passes.** The root's working directory, each time its record reports one (`appeared` and
/// `changed`), and a `ProjectRule` made with the account's real home folder. Nothing but the root's own directory: a
/// child's folder is not the session's project. A session with no project, or whose project is not known, is held to
/// the strictest of its agent's scopes, since the decision table cannot tell the two apart (policy-engine §8.2).
public struct SessionProject: Sendable, Hashable {
    /// What is known of the project, so far.
    public private(set) var finding: ProjectFinding

    /// Whether a known working directory has fixed the project. Before that, `finding` is `notKnown`.
    public private(set) var isFixed: Bool

    /// How many times the root's known working directory changed after the project was fixed.
    public private(set) var directoryChanges: Int

    private var lastKnown: ObservedString?

    /// Makes the project of a session whose root's working directory has not been seen yet.
    public init() {
        finding = .notKnown(.notReported)
        isFixed = false
        directoryChanges = 0
        lastKnown = nil
    }

    /// Takes in the root's working directory as the provider reports it each time it does.
    public mutating func observe(_ directory: Observed<ObservedString>, rule: ProjectRule) {
        switch directory {
        case let .unknown(reason):
            if !isFixed {
                finding = .notKnown(reason)
            }
        case let .known(path):
            if !isFixed {
                finding = rule.finding(for: directory)
                isFixed = true
            } else if let lastKnown, !lastKnown.untrusted.utf8.elementsEqual(path.untrusted.utf8) {
                directoryChanges += 1
            }
            lastKnown = path
        }
    }
}
