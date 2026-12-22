// SPDX-License-Identifier: Apache-2.0

import SightNet

// A domain entry covers every name under its domain, so one on a public suffix (`co.uk`, `github.io`) covers names of
// people who have nothing to do with each other. The person cannot save a new one unless it stops. One saved before can
// become one with an app update that brings a newer suffix list, and that must never cost the filter its pauses.

public extension PolicyCompiler {
    /// Every domain entry of the policy that is on a public suffix and does not stop, scopes first, in the policy's
    /// order. A Never entry and a Stop rule may name a suffix, so they are not listed. Nothing is listed while the
    /// suffix list is not known, since nothing then shows which domains are suffixes.
    ///
    /// The app asks it after an update, to tell the person which entries are no longer in force. The table does not
    /// depend on anyone asking: `compile` leaves those entries out by itself.
    func entriesOnPublicSuffixes(in policy: Policy) -> [PublicSuffixEntry] {
        findings(in: policy).map(\.entry)
    }

    /// Admits a policy the person changed (`AdmittedPolicy.init`), and refuses a new entry on a public suffix that does
    /// not stop (`domainIsPublicSuffix`). `saved` is the policy the change was made to.
    ///
    /// An entry is not new if the saved policy has the same one, in the same list of any scope of the same actor, or in
    /// a rule for the same subject with the same verdict. So an entry a newer suffix list has put on a suffix never
    /// makes another change refused, a pause least of all. A policy read from storage has no change to look at:
    /// `AdmittedPolicy.init` alone admits it.
    func admit(_ policy: Policy, changedFrom saved: AdmittedPolicy) throws(CompileRefusal) -> AdmittedPolicy {
        let admitted = try AdmittedPolicy(policy)
        let before = Set(findings(in: saved.policy).map(\.holding))
        guard findings(in: policy).allSatisfy({ before.contains($0.holding) }) else { throw .domainIsPublicSuffix }
        return admitted
    }
}

extension PolicyCompiler {
    /// Whether the table leaves the entry out: it lets flows through, and is on a public suffix.
    func leavesOut(_ entry: ScopeEntry, verdict: Verdict) -> Bool {
        guard case let .domain(name) = entry.target else { return false }
        return domainKind(name, verdict: verdict) == nil
    }

    /// How an entry on a domain is held, or `nil` if it is left out.
    ///
    /// - A public suffix, under either section of the list: an entry that lets flows through is left out, so what
    ///   decides instead is never looser. One that notes, holds or stops stays a domain, as it was before the list
    ///   named the suffix, since without it a looser entry could decide.
    /// - The list not known, so nothing shows that the domain is not a suffix: an entry that lets flows through is held
    ///   as an exact host, and one that notes, holds or stops stays a domain, which a name under it then matches only
    ///   unconfirmed.
    ///
    /// An entry that lets flows through is not held as an exact host where the list is known. In a rule the decoder
    /// refuses that, and the filter would refuse the whole table; and a rule rewritten to name the host would be
    /// applied before a Stop on the same domain (policy-engine §2, §8.3).
    func domainKind(_ name: DomainName, verdict: Verdict) -> TableNameEntry.Kind? {
        let loosens = EntryEffect(verdict) == .loosens
        return switch suffixes.registrableDomain(of: name.host, in: .icannAndPrivate) {
        case .domain: .domain
        case .notKnown: loosens ? .host : .domain
        case .none: loosens ? nil : .domain
        }
    }

    /// An entry on a public suffix, and what makes it the same entry in another version of the policy.
    private struct Finding {
        let entry: PublicSuffixEntry
        let holding: Holding
    }

    /// Whose an entry is and what it does, whichever scope or rule it is written in.
    private enum Holding: Hashable {
        case scope(ActorRef, ScopeList, ScopeEntry)
        case rule(RuleSubject, Verdict, ScopeEntry)
    }

    private func findings(in policy: Policy) -> [Finding] {
        var findings: [Finding] = []
        for scope in policy.scopes {
            for list in ScopeList.allCases {
                findings += scope.entries(list).compactMap { entry in
                    finding(entry, list.verdict, .scope(scope.id, list), .scope(scope.owner, list, entry))
                }
            }
        }
        findings += policy.rules.compactMap { rule in
            finding(
                rule.destination,
                rule.verdict,
                .rule(rule.id),
                .rule(rule.subject, rule.verdict, rule.destination)
            )
        }
        return findings
    }

    private func finding(
        _ entry: ScopeEntry,
        _ verdict: Verdict,
        _ place: PublicSuffixEntry.Place,
        _ holding: Holding
    ) -> Finding? {
        guard verdict != .stop, case let .domain(name) = entry.target,
              suffixes.registrableDomain(of: name.host, in: .icannAndPrivate) == .none
        else { return nil }
        let isInForce = !leavesOut(entry, verdict: verdict)
        return Finding(entry: PublicSuffixEntry(place: place, entry: entry, isInForce: isInForce), holding: holding)
    }
}
