// SPDX-License-Identifier: Apache-2.0

/// What a table's pauses, rules and grants say of a flow for one member, whatever the mode.
///
/// What is said of a session is that session's alone. What is said of an agent in a project, and of an agent, is the
/// same for each of its sessions there, so it is worked out once for all of them.
struct MemberRules {
    /// The pause of its actor, or of all agents. Nothing else is worked out then.
    var pause: Finding?

    /// The rules that name the session.
    var ofSession = RuleMatches()

    /// The rules for the agent in the session's project or, where nobody can say which that is, in any project.
    var ofProject = RuleMatches()

    /// The rules for the actor.
    var ofActor = RuleMatches()

    /// The first live grant for the session, unless it has ended.
    var sessionGrant: GrantID?

    /// The first live grant for the actor.
    var actorGrant: GrantID?

    /// The grant that answers, which is the session's own if it has one.
    var grant: PolicyEvaluator.Outcome? {
        guard let id = sessionGrant ?? actorGrant else { return nil }
        return PolicyEvaluator.Outcome(
            finding: Finding(verdict: .pass, reason: .grant, grant: id),
            isSessionsOwn: sessionGrant != nil
        )
    }

    /// The first rule that decides among those that name the member, apart from those for everyone.
    var naming: RuleMatches.Match? {
        ofSession.deciding ?? ofProject.deciding ?? ofActor.deciding
    }
}
