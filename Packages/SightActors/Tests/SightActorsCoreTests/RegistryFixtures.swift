// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

// Fixtures for the registry. Every team, signing identifier, path, host, name and vendor here is made up: teams
// are EXAMPLETM1 to EXAMPLETM9, identifiers are com.example.*, paths are under /opt/example or in an invented
// /Applications/Example… app, hosts end in .example. None is a real product's fingerprint (hard rule 8).

/// A JSON value written by a test, member order and repeated keys included, so that a file can be made with exactly
/// one thing wrong.
enum JSONValue: Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral
{
    case object([(String, JSONValue)])
    case array([JSONValue])
    case string(String)
    case number(String)
    case bool(Bool)
    case null
    /// Text written exactly as given.
    case raw(String)

    init(stringLiteral value: String) {
        self = .string(value)
    }

    init(integerLiteral value: Int) {
        self = .number(String(value))
    }

    init(booleanLiteral value: Bool) {
        self = .bool(value)
    }

    init(arrayLiteral elements: JSONValue...) {
        self = .array(elements)
    }

    init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(elements)
    }

    /// The value as JSON text.
    var text: String {
        switch self {
        case let .object(members):
            "{" + members.map { Self.quoted($0.0) + ":" + $0.1.text }.joined(separator: ",") + "}"
        case let .array(elements):
            "[" + elements.map(\.text).joined(separator: ",") + "]"
        case let .string(value):
            Self.quoted(value)
        case let .number(value), let .raw(value):
            value
        case let .bool(value):
            value ? "true" : "false"
        case .null:
            "null"
        }
    }

    /// The value as the bytes of a file.
    var bytes: [UInt8] {
        Array(text.utf8)
    }

    /// The same object with members added at the end and others taken out.
    func with(_ extra: [(String, JSONValue)] = [], without omitted: Set<String> = []) -> JSONValue {
        guard case let .object(members) = self else { return self }
        return .object(members.filter { !omitted.contains($0.0) } + extra)
    }

    /// JSON text for a string: quotes, backslashes and control characters escaped, everything else as it is.
    static func quoted(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\u{00}" ..< "\u{20}": result += String(format: "\\u%04X", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}

/// Schema 1 files and their parts, each valid unless a test changes one thing.
enum RegistryFile {
    static func file(
        schema: JSONValue = 1,
        kind: JSONValue = "agents",
        sequence: JSONValue = 1,
        updated: JSONValue = "2026-12-10",
        agents: JSONValue = [entry()]
    ) -> JSONValue {
        ["schema": schema, "kind": kind, "sequence": sequence, "updated": updated, "agents": agents]
    }

    /// An entry. Unless a test names it, its name follows its key, so that two entries in one file have two names.
    static func entry(
        key: JSONValue = "example-agent",
        name: JSONValue? = nil,
        vendor: JSONValue = "Example Vendor",
        kind: JSONValue = "agent",
        surface: JSONValue = "cli",
        sessionRoot: JSONValue = true,
        match: JSONValue = [signature()],
        modelHosts: JSONValue = ["api.agent.example"],
        defaultScope: JSONValue = "coding-agent"
    ) -> JSONValue {
        var shown: JSONValue = "Example Agent"
        if let name {
            shown = name
        } else if case let .string(text) = key, text != "example-agent" {
            shown = .string("Example " + text)
        }
        return [
            "key": key, "name": shown, "vendor": vendor, "kind": kind, "surface": surface,
            "sessionRoot": sessionRoot, "match": match, "modelHosts": modelHosts, "defaultScope": defaultScope,
        ]
    }

    static func signature(team: JSONValue = "EXAMPLETM1", id: JSONValue = "com.example.agent") -> JSONValue {
        ["kind": "codeSignature", "teamId": team, "signingId": id]
    }

    static func path(directory: JSONValue = "/opt/example/bin", name: JSONValue = "example-agent") -> JSONValue {
        ["kind": "executablePath", "directory": directory, "name": name]
    }

    /// Reads a file's bytes.
    static func read(_ value: JSONValue) throws(RegistryRefusal) -> AgentRegistry {
        try AgentRegistry(decoding: value.bytes)
    }

    /// The refusal for a file, or `nil` if it is read.
    static func refusal(_ value: JSONValue) -> RegistryRefusal? {
        refusal(value.bytes)
    }

    static func refusal(_ bytes: [UInt8]) -> RegistryRefusal? {
        do {
            _ = try AgentRegistry(decoding: bytes)
            return nil
        } catch {
            return error
        }
    }

    /// A digest for tests. The core does not compute digests; these bytes stand for one.
    static func digest(_ seed: UInt8 = 1) -> RegistryDigest {
        RegistryDigest(bytes: (0 ..< 32).map { UInt8(truncatingIfNeeded: Int($0) &* 7 &+ Int(seed)) })!
    }

    /// A matcher for a file that must be read.
    static func matcher(_ value: JSONValue) throws -> AgentMatcher {
        try AgentMatcher(AgentRegistry(decoding: value.bytes), digest: digest())
    }
}

/// Records for the matcher, each with only a path and a signature, the two things it reads.
enum Record {
    static let started = Date(timeIntervalSince1970: 1_796_000_000)

    static func signing(
        team: String? = "EXAMPLETM1",
        id: String = "com.example.agent",
        validity: SignatureValidity = .anchoredToApple,
        adHoc: Bool = false,
        platform: Bool = false
    ) -> Observed<SigningIdentity> {
        .known(
            SigningIdentity(
                signingIdentifier: ObservedString(id),
                teamIdentifier: team.map(ObservedString.init),
                isPlatformBinary: platform,
                isAdHoc: adHoc,
                validity: validity
            )
        )
    }

    static func process(
        path: Observed<ObservedString> = .known(ObservedString("/opt/example/other/elsewhere")),
        signing: Observed<SigningIdentity> = .unknown(.notReported),
        name: String = "example-agent"
    ) -> ObservedProcess {
        ObservedProcess(
            key: ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000),
            source: .sampling,
            parent: .known(ProcessKey(pid: 1, startMicroseconds: 1_795_000_000_000_000)),
            ownerUserID: .known(501),
            executablePath: path,
            name: .known(ObservedString(name)),
            signing: signing,
            workingDirectory: .known(ObservedString("/opt/example/work")),
            responsible: .unknown(.notCovered),
            firstSeen: started,
            lastSeen: started,
            exit: nil
        )
    }

    static func at(_ path: String, _ signing: Observed<SigningIdentity> = .unknown(.notReported)) -> ObservedProcess {
        process(path: .known(ObservedString(path)), signing: signing)
    }

    /// Observed text decoded from a record that says it was cut, as a provider across XPC would send it.
    static func truncated(_ text: String) -> ObservedString {
        let json = "{\"text\":" + JSONValue.quoted(text) + ",\"truncated\":true}"
        return try! JSONDecoder().decode(ObservedString.self, from: Data(json.utf8))
    }
}
