// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

/// What the old rules gave, written out for the differential test, and the inputs it builds from them.
extension OneHostNameDifferentialTests {
    /// The policy's refusal for each of the rule's, written out here rather than taken from the code.
    static func modelRefusal(_ refusal: HostNameRefusal) -> ModelRefusal {
        switch refusal {
        case .empty: .nameEmpty
        case .notASCII: .nameNotASCII
        case .tooLong: .nameTooLong
        case .endsWithDot: .nameEndsWithDot
        case .labelEmpty: .labelEmpty
        case .labelTooLong: .labelTooLong
        case .byteNotAllowed: .nameByteNotAllowed
        case .labelHyphenAtEdge: .labelHyphenAtEdge
        case .oneLabel: .nameHasOneLabel
        case .lastLabelStartsWithDigit: .lastLabelStartsWithDigit
        }
    }

    /// What the policy reads where the old parser read `old`: the same, but for a name of more than 16 labels (B6).
    static func listed(_ old: Result<[UInt8], ModelRefusal>) -> Result<[UInt8], ModelRefusal> {
        old.flatMap { name in
            name.count(where: { $0 == FrozenBytes.dot }) < 16 ? .success(name) : .failure(.nameHasTooManyLabels)
        }
    }

    /// A registry file of one agent whose one model host is `host`, written as a JSON string.
    static func registryFile(modelHost host: String) -> [UInt8] {
        var quoted = "\""
        for scalar in host.unicodeScalars {
            switch scalar {
            case "\"": quoted += "\\\""
            case "\\": quoted += "\\\\"
            case let control where control.value < 0x20:
                quoted += "\\u00" + (control.value < 0x10 ? "0" : "") + String(control.value, radix: 16)
            default: quoted.unicodeScalars.append(scalar)
            }
        }
        quoted += "\""
        let entry = #"{"key":"example-agent","name":"Example Agent","vendor":"Example Vendor","kind":"agent","#
            + #""surface":"cli","sessionRoot":true,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM1","#
            + #""signingId":"com.example.agent"}],"modelHosts":["# + quoted + #"],"defaultScope":"coding-agent"}"#
        return Array((#"{"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":["# + entry + "]}")
            .utf8)
    }

    /// Whether a name's last label starts with a digit: the one rule the parsers did not apply before.
    static func lastLabelStartsWithDigit(_ name: [UInt8]) -> Bool {
        let last = name.split(separator: FrozenBytes.dot, omittingEmptySubsequences: false).last ?? []
        return last.first.map(FrozenBytes.isDigit) ?? false
    }

    // MARK: What the old DNS rule gave

    /// The reading of `NameWireMessages.dnsAsking(labels)` under the old rule, where `usable` is what it said of the
    /// name.
    static func oldAsked(_ labels: [[UInt8]], usable: Bool) -> DNSAnswerReading {
        guard NameWireMessages.wire(labels).count <= 255 else { return .malformed(.nameTooLong) }
        guard usable else { return .notUsed(.askedNameUnusable) }
        return .answer(DNSAnswer(
            askedName: ObservedString(dotted(labels)),
            addresses: [DNSAnswer.Address(address: NameWireMessages.address, timeToLive: 3600)],
            aliasLinks: 0,
            recordsExamined: 1,
            recordsSkipped: 0,
            unusableNames: 0,
            isTruncated: false,
            limitsReached: []
        ))
    }

    /// The reading of `NameWireMessages.dnsAlias(to: labels)` under the old rule, where `usable` is what it said of
    /// the target.
    static func oldAlias(_ labels: [[UInt8]], usable: Bool) -> DNSAnswerReading {
        guard NameWireMessages.wire(labels).count <= 255 else { return .malformed(.nameTooLong) }
        if usable, dotted(labels) == "start.example" {
            return .malformed(.aliasLoop)
        }
        return .answer(DNSAnswer(
            askedName: ObservedString("start.example"),
            addresses: usable ? [DNSAnswer.Address(address: NameWireMessages.address, timeToLive: 3600)] : [],
            aliasLinks: usable ? 1 : 0,
            recordsExamined: 2,
            recordsSkipped: usable ? 0 : 1,
            unusableNames: usable ? 0 : 2,
            isTruncated: false,
            limitsReached: []
        ))
    }

    static func dotted(_ labels: [[UInt8]]) -> String {
        text(Array(labels.map { $0.map(FrozenBytes.folded) }.joined(separator: [FrozenBytes.dot])))
    }
}

/// Text from bytes as a provider would hold it: where the bytes are not UTF-8, each byte of 0x80 or above is replaced,
/// and every rule refuses them.
func text(_ bytes: [UInt8]) -> String {
    String(validating: bytes, as: UTF8.self)
        ?? String(String.UnicodeScalarView(bytes.map { $0 < 0x80 ? Unicode.Scalar($0) : "\u{FFFD}" }))
}

func describe(_ bytes: [UInt8]?) -> String {
    bytes.map { "\"\(escaped($0))\"" } ?? "no name"
}

func escaped(_ bytes: [UInt8]) -> String {
    var shown = ""
    for byte in bytes.prefix(48) {
        if (0x21 ... 0x7E).contains(byte), byte != UInt8(ascii: "\\") {
            shown.append(Character(Unicode.Scalar(byte)))
        } else {
            shown += "\\x" + String(byte, radix: 16)
        }
    }
    return bytes.count > 48 ? shown + "…(\(bytes.count) bytes)" : shown
}

/// The first few disagreements, each with the input and where it came from.
struct Problems: CustomStringConvertible {
    private(set) var count = 0
    private var first: [String] = []

    var isEmpty: Bool {
        first.isEmpty
    }

    mutating func add(_ input: NameRuleInputs.Input, _ what: String) {
        count += 1
        if first.count < 5 {
            first.append("\(input.origin) \"\(escaped(input.bytes))\": \(what)")
        }
    }

    var description: String {
        "\(count) disagreements, the first: \(first.joined(separator: "; "))"
    }
}
