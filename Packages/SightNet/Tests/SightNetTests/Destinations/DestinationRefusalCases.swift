// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// Knowledge base files with one thing wrong in the file, its placeholder or a service, and the refusal each must give
/// (destinations.md §6.2). The domains' cases are in `DestinationDomainRefusalCases`.
enum DestinationRefusalCases {
    static func with(_ service: FixtureJSON) -> FixtureJSON {
        KnowledgeFile.with(service)
    }

    static let file: [RefusalCase] = [
        RefusalCase("schema 2", KnowledgeFile.file(schema: 2), .newerSchema),
        RefusalCase("a newer schema with a placeholder", KnowledgeFile.file(schema: 2, kind: "VERIFY"), .newerSchema),
        RefusalCase("a newer schema of another kind", KnowledgeFile.file(schema: 9, kind: "agents"), .newerSchema),
        RefusalCase("schema 0", KnowledgeFile.file(schema: 0), .unsupportedSchema),
        RefusalCase("a negative schema", KnowledgeFile.file(schema: .number("-1")), .unsupportedSchema),
        RefusalCase("a schema with a fraction", KnowledgeFile.file(schema: .number("1.0")), .unsupportedSchema),
        RefusalCase("a schema as text", KnowledgeFile.file(schema: "1"), .wrongType),
        RefusalCase("no schema", KnowledgeFile.file().with(without: ["schema"]), .missingField),
        RefusalCase("the agent registry's kind", KnowledgeFile.file(kind: "agents"), .wrongFileKind),
        RefusalCase("a kind in other letters", KnowledgeFile.file(kind: "Destinations"), .wrongFileKind),
        RefusalCase("a kind with a space", KnowledgeFile.file(kind: "destinations "), .wrongFileKind),
        RefusalCase("no kind", KnowledgeFile.file().with(without: ["kind"]), .missingField),
        RefusalCase("a kind as a number", KnowledgeFile.file(kind: 1), .wrongType),
        RefusalCase("sequence 0", KnowledgeFile.file(sequence: 0), .badSequence),
        RefusalCase("a negative sequence", KnowledgeFile.file(sequence: .number("-3")), .badSequence),
        RefusalCase("a sequence with an exponent", KnowledgeFile.file(sequence: .number("1e3")), .badSequence),
        RefusalCase(
            "a sequence of 19 digits",
            KnowledgeFile.file(sequence: .number("1234567890123456789")),
            .badSequence
        ),
        RefusalCase("a sequence as text", KnowledgeFile.file(sequence: "1"), .wrongType),
        RefusalCase("a day that does not exist", KnowledgeFile.file(updated: "2026-02-29"), .badDate),
        RefusalCase("a date with a time", KnowledgeFile.file(updated: "2026-12-11T00:00:00Z"), .badDate),
        RefusalCase("a date as a number", KnowledgeFile.file(updated: 20_261_211), .wrongType),
        RefusalCase("services as an object", KnowledgeFile.file(services: KnowledgeFile.service()), .wrongType),
        RefusalCase("a service as text", KnowledgeFile.file(services: ["code.example"]), .wrongType),
        RefusalCase("a field the file does not define", KnowledgeFile.file().with([("agents", [])]), .unknownField),
        RefusalCase(
            "a field the file does not define, in other letters",
            KnowledgeFile.file().with([("Services", [])]),
            .unknownField
        ),
    ] + ["sequence", "updated", "services"].map {
        RefusalCase("a file with no \($0)", KnowledgeFile.file().with(without: [$0]), .missingField)
    }

    static let placeholder: [RefusalCase] = [
        RefusalCase("a name still to be checked", with(KnowledgeFile.service(name: "VERIFY")), .placeholder),
        RefusalCase("an owner still to be checked", with(KnowledgeFile.service(owner: "Example VERIFY")), .placeholder),
        RefusalCase(
            "a domain still to be checked",
            with(KnowledgeFile.service(domains: ["verify.example", "VERIFY"])),
            .placeholder
        ),
        RefusalCase(
            "a source still to be checked",
            with(KnowledgeFile.service(sources: ["https://VERIFY.example"])),
            .placeholder
        ),
        RefusalCase("a placeholder in a key of the file", KnowledgeFile.file().with([("VERIFY", 1)]), .placeholder),
        RefusalCase(
            "a placeholder written with an escape",
            .raw(KnowledgeFile.with(KnowledgeFile.service(description: "x")).text
                .replacingOccurrences(of: "\"x\"", with: "\"\\u0056ERIFY\"")),
            .placeholder
        ),
    ]

    static let service: [RefusalCase] = [
        RefusalCase("an empty key", with(KnowledgeFile.service(key: "")), .badKey),
        RefusalCase("a key with capitals", with(KnowledgeFile.service(key: "Example-Host")), .badKey),
        RefusalCase("a key with a dot", with(KnowledgeFile.service(key: "code.example")), .badKey),
        RefusalCase("a key with a Cyrillic letter", with(KnowledgeFile.service(key: "ex\u{0430}mple")), .badKey),
        RefusalCase(
            "a key of 65 bytes",
            with(KnowledgeFile.service(key: .string(String(repeating: "k", count: 65)))),
            .badKey
        ),
        RefusalCase("a key as a number", with(KnowledgeFile.service(key: 7)), .wrongType),
        RefusalCase(
            "a repeated key",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(name: "First"),
                KnowledgeFile.service(name: "Second", domains: ["other.example"]),
            ]),
            .repeatedKey
        ),
        RefusalCase("an empty name", with(KnowledgeFile.service(name: "")), .badDisplayText),
        RefusalCase(
            "a right-to-left override in a name",
            with(KnowledgeFile.service(name: "Example \u{202E}tsoH")),
            .badDisplayText
        ),
        RefusalCase(
            "a zero-width space in an owner",
            with(KnowledgeFile.service(owner: "Exam\u{200B}ple")),
            .badDisplayText
        ),
        RefusalCase(
            "a line feed in a description",
            with(KnowledgeFile.service(description: "One\nTwo")),
            .badDisplayText
        ),
        RefusalCase("an owner starting with a space", with(KnowledgeFile.service(owner: " Example")), .badDisplayText),
        RefusalCase(
            "a character from Unicode 16.0 in a name",
            with(KnowledgeFile.service(name: "Example \u{1FAE9}")),
            .badDisplayText
        ),
        RefusalCase(
            "a name of 65 bytes",
            with(KnowledgeFile.service(name: .string(String(repeating: "n", count: 65)))),
            .badDisplayText
        ),
        RefusalCase(
            "an owner of 65 bytes",
            with(KnowledgeFile.service(owner: .string(String(repeating: "o", count: 65)))),
            .badDisplayText
        ),
        RefusalCase(
            "a description of 161 bytes",
            with(KnowledgeFile.service(description: .string(String(repeating: "d", count: 161)))),
            .badDisplayText
        ),
        RefusalCase(
            "two names, one with an accent composed and one decomposed",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "first", name: "Caf\u{E9}", domains: ["first.example"]),
                KnowledgeFile.service(key: "second", name: "Cafe\u{301}", domains: ["second.example"]),
            ]),
            .repeatedName
        ),
        RefusalCase(
            "two names alike",
            KnowledgeFile.file(services: [
                KnowledgeFile.service(key: "first", name: "Example", domains: ["first.example"]),
                KnowledgeFile.service(key: "second", name: "Example", domains: ["second.example"]),
            ]),
            .repeatedName
        ),
        RefusalCase(
            "a category by its shown name",
            with(KnowledgeFile.service(category: "Code hosting")),
            .unknownValue
        ),
        RefusalCase(
            "a category in the singular",
            with(KnowledgeFile.service(category: "package-registry")),
            .unknownValue
        ),
        RefusalCase(
            "the person's own services as a category",
            with(KnowledgeFile.service(category: "your-own-services")),
            .unknownValue
        ),
        RefusalCase(
            "unrecognized as a category",
            with(KnowledgeFile.service(category: "unrecognized")),
            .unknownValue
        ),
        RefusalCase(
            "this Mac only as a category",
            with(KnowledgeFile.service(category: "this-mac-only")),
            .unknownValue
        ),
        RefusalCase(
            "a category with a trailing space",
            with(KnowledgeFile.service(category: "messaging ")),
            .unknownValue
        ),
        RefusalCase("a category as a list", with(KnowledgeFile.service(category: ["messaging"])), .wrongType),
        RefusalCase("no domain", with(KnowledgeFile.service(domains: [])), .badDomainCount),
        RefusalCase(
            "33 domains",
            with(KnowledgeFile.service(domains: .array((0 ..< 33).map { .string("d\($0).example") }))),
            .badDomainCount
        ),
        RefusalCase(
            "9 shared domains",
            with(KnowledgeFile
                .service(sharedDomains: .array((0 ..< 9).map { .string("s\($0).pages.example") }))),
            .badDomainCount
        ),
        RefusalCase("domains as text", with(KnowledgeFile.service(domains: "code.example")), .wrongType),
        RefusalCase("a domain as a number", with(KnowledgeFile.service(domains: [1])), .wrongType),
        RefusalCase("no source", with(KnowledgeFile.service(sources: [])), .badSourceCount),
        RefusalCase(
            "five sources",
            with(KnowledgeFile
                .service(sources: .array((0 ..< 5).map { .string("https://code.example/\($0)") }))),
            .badSourceCount
        ),
        RefusalCase(
            "a source over plain HTTP",
            with(KnowledgeFile.service(sources: ["http://code.example/docs"])),
            .badSource
        ),
        RefusalCase(
            "a source in capitals",
            with(KnowledgeFile.service(sources: ["HTTPS://code.example/docs"])),
            .badSource
        ),
        RefusalCase(
            "a source with a space",
            with(KnowledgeFile.service(sources: ["https://code.example/a b"])),
            .badSource
        ),
        RefusalCase("a source with no host", with(KnowledgeFile.service(sources: ["https:///docs"])), .badSource),
        RefusalCase("a source that is only the scheme", with(KnowledgeFile.service(sources: ["https://"])), .badSource),
        RefusalCase(
            "a source with a non-ASCII letter",
            with(KnowledgeFile.service(sources: ["https://code.example/caf\u{E9}"])),
            .badSource
        ),
        RefusalCase(
            "a source with a control byte",
            with(KnowledgeFile.service(sources: ["https://code.example/\u{7F}"])),
            .badSource
        ),
        // The strict reader's limit on a string is the source's own, so it refuses a longer source first.
        RefusalCase(
            "a source of 257 bytes",
            with(KnowledgeFile.service(sources: .array([.string("https://code.example/"
                    + String(repeating: "a", count: 236))]))),
            .textTooLong
        ),
        RefusalCase("a source as a number", with(KnowledgeFile.service(sources: [1])), .wrongType),
        RefusalCase(
            "a field the service does not define",
            with(KnowledgeFile.service().with([("homepage", "https://code.example")])),
            .unknownField
        ),
        RefusalCase(
            "the agent registry's model hosts in a service",
            with(KnowledgeFile.service().with([("modelHosts", [])])),
            .unknownField
        ),
    ] + ["key", "name", "owner", "category", "description", "domains", "sharedDomains", "sources"].map {
        RefusalCase("a service with no \($0)", with(KnowledgeFile.service().with(without: [$0])), .missingField)
    }

    // Text that is not a domain in the written form, each in the list of domains and in the shared list.

    static let all = file + placeholder + service + DestinationDomainRefusalCases.domain
}
