// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Reads the value of a keyed term by its key (filter-language.md §4). Its work is linear in the value, which the lexer
/// has already held to `FilterLimits.valueBytes`.
enum FilterValueReader {
    static func term(_ token: FilterKeyedToken, subject: FilterSubject) throws(FilterError) -> FilterTerm {
        let key = token.key
        guard token.relation == .equal || key.isOrdered else {
            throw FilterError(.operatorNotAllowed(key), token.relationRange)
        }
        guard !token.isQuoted || takesText(key) else { throw FilterError(.quotesNotAllowed(key), token.valueRange) }
        if !token.isQuoted, key != .has, token.value.allSatisfy({ $0 == "*" }) {
            throw FilterError(.wildcardAlone(key), token.valueRange)
        }
        switch key {
        case .actor, .process, .session, .rule:
            return textTerm(key, text(token))
        case .host:
            return try .host(host(token))
        case .address:
            return try .address(address(token))
        case .port, .pid:
            return try numberTerm(token)
        case .dir, .protocol, .verdict, .has:
            return try wordTerm(token, subject: subject)
        case .tls:
            return try .tls(tls(token))
        case .sent, .received, .bytes, .length, .duration:
            return try amountTerm(token)
        }
    }

    /// Whether a key's value may be written in quotes: the keys whose values are names.
    static func takesText(_ key: FilterKey) -> Bool {
        switch key {
        case .actor, .process, .session, .rule, .host: true
        default: false
        }
    }

    private static func textTerm(_ key: FilterKey, _ text: FilterText) -> FilterTerm {
        switch key {
        case .actor: .actor(text)
        case .process: .process(text)
        case .session: .session(text)
        default: .rule(text)
        }
    }

    /// Quoted text is exact; bare text folds, and is a pattern when it has a star.
    private static func text(_ token: FilterKeyedToken) -> FilterText {
        guard !token.isQuoted else { return .exact(token.value) }
        guard token.value.contains("*") else { return .folded(token.value) }
        return .pattern(token.value.split(separator: "*", omittingEmptySubsequences: false).map(Array.init))
    }

    /// A bare name, a bare `*.` and a name, or quoted text.
    private static func host(_ token: FilterKeyedToken) throws(FilterError) -> FilterHost {
        guard !token.isQuoted else { return .quoted(token.value) }
        let text = String(String.UnicodeScalarView(token.value))
        if token.value.starts(with: ["*", "."]) {
            let rest = String(String.UnicodeScalarView(token.value.dropFirst(2)))
            guard let name = HostName(ObservedString(rest)) else {
                throw FilterError(.badValue(.host), token.valueRange)
            }
            return .domain(name)
        }
        if !token.value.contains("*"), let name = HostName(ObservedString(text)) {
            return .name(name)
        }
        do throws(AddressTextRefusal) {
            _ = try AddressPrefix(text: text)
        } catch {
            switch error {
            case .port, .bitsPastPrefix: break
            default: throw FilterError(.badValue(.host), token.valueRange)
            }
        }
        throw FilterError(.looksLikeAddress, token.valueRange)
    }

    private static func address(_ token: FilterKeyedToken) throws(FilterError) -> AddressPrefix {
        do throws(AddressTextRefusal) {
            return try AddressPrefix(text: String(String.UnicodeScalarView(token.value)))
        } catch {
            switch error {
            case .port: throw FilterError(.addressWithPort, token.valueRange)
            case let .bitsPastPrefix(prefix): throw FilterError(.bitsPastPrefix(prefix), token.valueRange)
            default: throw FilterError(.badValue(.address), token.valueRange)
            }
        }
    }

    /// `port:` from 0 to 65,535, compared; `pid:` from 1 to 2,147,483,647.
    private static func numberTerm(_ token: FilterKeyedToken) throws(FilterError) -> FilterTerm {
        let isPort = token.key == .port
        guard token.value.allSatisfy(FilterScalars.isASCIIDigit) else {
            throw FilterError(.badValue(token.key), token.valueRange)
        }
        let maximum = isPort ? UInt64(UInt16.max) : UInt64(Int32.max)
        var number: UInt64 = 0
        for digit in token.value {
            number = number * 10 + UInt64(digit.value - 0x30)
            guard number <= maximum else { throw FilterError(.outOfRange(token.key), token.valueRange) }
        }
        if isPort {
            return .port(FilterComparison(token.relation, UInt16(number)))
        }
        guard number >= 1 else { throw FilterError(.outOfRange(.pid), token.valueRange) }
        return .pid(Int32(number))
    }

    /// One of the words a key takes, in any ASCII case.
    private static func wordTerm(_ token: FilterKeyedToken, subject: FilterSubject) throws(FilterError) -> FilterTerm {
        let word = FilterScalars.asciiLowercased(token.value)
        let term: FilterTerm? = switch token.key {
        case .dir: ["out": FilterTerm.direction(.outbound), "in": .direction(.inbound)][word]
        case .protocol: FilterProtocol(rawValue: word).map { .protocol($0) }
        case .verdict: FilterVerdict(rawValue: word).map { .verdict($0) }
        default: try hasTerm(word, token, subject: subject)
        }
        guard let term else { throw FilterError(.badValue(token.key), token.valueRange) }
        return term
    }

    /// `has:` and a key that belongs to the subject, other than `has`.
    private static func hasTerm(
        _ word: String,
        _ token: FilterKeyedToken,
        subject: FilterSubject
    ) throws(FilterError) -> FilterTerm? {
        guard let key = FilterKey(rawValue: word), key != .has else { return nil }
        guard key.subjects.contains(subject) else { throw FilterError(.keyNotForSubject(key), token.valueRange) }
        return .has(key)
    }

    /// `none`, with equality only, or a version from 1.0 to 1.3, compared.
    private static func tls(_ token: FilterKeyedToken) throws(FilterError) -> FilterTLS {
        let word = FilterScalars.asciiLowercased(token.value)
        if word == "none" {
            guard token.relation == .equal else { throw FilterError(.operatorNotAllowed(.tls), token.relationRange) }
            return .notUsed
        }
        let versions: [String: TLSProtocolVersion] = ["1.0": .tls10, "1.1": .tls11, "1.2": .tls12, "1.3": .tls13]
        guard let version = versions[word] else { throw FilterError(.badValue(.tls), token.valueRange) }
        return .version(FilterComparison(token.relation, version))
    }

    /// A size in bytes, or a duration in milliseconds, compared.
    private static func amountTerm(_ token: FilterKeyedToken) throws(FilterError) -> FilterTerm {
        let amount: UInt64
        do throws(FilterAmount.Problem) {
            let isDuration = token.key == .duration
            amount = try isDuration ? FilterAmount.duration(token.value) : FilterAmount.size(token.value)
        } catch {
            let reason: FilterError.Reason = switch error {
            case .badValue: .badValue(token.key)
            case .missingUnit: .missingUnit
            case .outOfRange: .outOfRange(token.key)
            }
            throw FilterError(reason, token.valueRange)
        }
        let comparison = FilterComparison(token.relation, amount)
        switch token.key {
        case .sent: return .sent(comparison)
        case .received: return .received(comparison)
        case .bytes: return .bytes(comparison)
        case .length: return .length(comparison)
        default: return .duration(comparison)
        }
    }
}
