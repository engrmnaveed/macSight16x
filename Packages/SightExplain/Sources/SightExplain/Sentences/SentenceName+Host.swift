// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

public extension SentenceName {
    /// A host name, cut from the left at a dot when it is long, never inside its registrable domain.
    ///
    /// A host of `maximumCharacters` characters or fewer is shown whole. A longer one keeps as many whole labels from
    /// the right as fit with the ellipsis before them, and never fewer than its registrable domain under both sections
    /// of `suffixes`, so `github.com.<a long label>.evil.example` shows "…evil.example", and a customer's name under a
    /// shared suffix such as `github.io` stays whole. A registrable domain longer than the cut is shown whole after
    /// the ellipsis, and a host that is its own registrable domain, that has none, or whose registrable domain is not
    /// known because the list was not read, is shown whole: a cut is never guessed. The ellipsis stands directly
    /// before the first label kept, with no dot (a proposal).
    ///
    /// A host is ASCII (`HostName` refuses any other byte, so an internationalized name shows as its `xn--` labels),
    /// so it is never isolated, and it is never marked: it names where a connection went, not who made it. Look-alikes
    /// made of ASCII letters remain, such as a digit for a letter: a stated limit.
    init(host: HostName, suffixes: PublicSuffixList) {
        self.init(shown: Self.shown(host, suffixes: suffixes), readsAsAnother: false, isObserved: true)
    }
}

extension SentenceName {
    /// A host name that is never cut, for a line it has to itself, where the part a cut takes away can matter: 253
    /// ASCII characters at most.
    init(wholeHost host: HostName) {
        self.init(shown: host.untrusted, readsAsAnother: false, isObserved: true)
    }

    /// The host as a sentence shows it.
    static func shown(_ host: HostName, suffixes: PublicSuffixList) -> String {
        let whole = host.untrusted
        guard whole.utf8.count > maximumCharacters,
              case let .domain(domain) = suffixes.registrableDomain(of: host, in: .icannAndPrivate)
        else { return whole }
        var kept = domain
        var labels = domain.labelCount
        while labels < host.labelCount, let longer = host.lastLabels(labels + 1),
              longer.untrustedBytes.count + 1 <= maximumCharacters
        {
            kept = longer
            labels += 1
        }
        return kept == host ? whole : ellipsis + kept.untrusted
    }
}
