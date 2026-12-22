// SPDX-License-Identifier: Apache-2.0

import SightCore

extension FilterFacts {
    /// Whether the record has something for a key to read. A session, a rule, an address or a port there is none of
    /// is nothing to read; that a connection uses no TLS is, since `tls:none` asks for it.
    func has(_ key: FilterKey) -> Bool { // swiftlint:disable:this cyclomatic_complexity
        switch key {
        case .actor: return actor.isKnown
        case .process: return processName.isKnown
        case .pid: return pid.isKnown
        case .session: return session.hasValue()
        case .host: return hostName.isKnown
        case .address: return farAddress.hasValue()
        case .port: return farPort.hasValue()
        case .dir: return direction.isKnown
        case .protocol: return FilterProtocol.allCases.contains { uses($0) == .known(true) }
        case .length:
            guard case let .packet(length) = kind else { return false }
            return length.isKnown
        case .tls, .verdict, .rule, .sent, .received, .bytes, .duration:
            guard case let .connection(connection) = kind else { return false }
            return connection.hasOwn(key)
        // The parser takes no `has:has`.
        case .has: return false
        }
    }
}

private extension FilterConnection {
    /// `has(_:)` for the keys only a connection has.
    func hasOwn(_ key: FilterKey) -> Bool {
        switch key {
        case .tls: tls.isKnown
        case .verdict: verdict.isKnown
        case .rule: rule.hasValue()
        case .sent: sent.isKnown
        case .received: received.isKnown
        case .bytes: bytes.isKnown
        case .duration: duration.isKnown
        default: false
        }
    }
}

private extension Observed {
    /// Whether the fact is known and there is one.
    func hasValue<Wrapped>() -> Bool where Value == Wrapped? {
        guard case .known(.some) = self else { return false }
        return true
    }
}
