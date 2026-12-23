// SPDX-License-Identifier: Apache-2.0

import SightCore

extension FilterFacts {
    /// Whether the thing a key reads is there: yes when it is known to be, no when it is known not to be, and not known
    /// otherwise. A connection known to use no TLS has none, and `tls:none` finds it.
    func has(_ key: FilterKey) -> FilterAnswer { // swiftlint:disable:this cyclomatic_complexity
        switch key {
        case .actor: return actor.isThere
        case .process: return processName.isThere
        case .pid: return pid.isThere
        case .session: return session.isSomeThere()
        case .host: return hostName.isThere
        case .address: return farAddress.isSomeThere()
        case .port: return farPort.isSomeThere()
        case .dir: return direction.isThere
        case .protocol:
            // Yes if any is there, and no only when none can be.
            return FilterProtocol.allCases.reduce(.no) { $0.or(uses($1).answer { FilterAnswer($0) }) }
        case .length:
            guard case let .packet(length) = kind else { return .notKnown }
            return length.isThere
        case .tls, .verdict, .rule, .sent, .received, .bytes, .duration:
            guard case let .connection(connection) = kind else { return .notKnown }
            return connection.hasOwn(key)
        // The parser takes no `has:has`.
        case .has: return .notKnown
        }
    }
}

private extension FilterConnection {
    /// `has(_:)` for the keys only a connection has.
    func hasOwn(_ key: FilterKey) -> FilterAnswer {
        switch key {
        case .tls: tls.isSomeThere()
        case .verdict: verdict.isThere
        case .rule: rule.isSomeThere()
        case .sent: sent.isThere
        case .received: received.isThere
        case .bytes: bytes.isThere
        case .duration: duration.isThere
        default: .notKnown
        }
    }
}

private extension Observed {
    /// Whether there is one, for a fact every record has: never no, since one that is not known is still there.
    var isThere: FilterAnswer {
        answer { _ in .yes }
    }

    /// Whether there is one, for a fact that can be known to be none.
    func isSomeThere<Wrapped>() -> FilterAnswer where Value == Wrapped? {
        answer { FilterAnswer($0 != nil) }
    }
}
