// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A recognized service is named only by an entry the knowledge base's reader validated (`ServiceName.init(service:)`),
/// never by text a caller hands in.
struct ServiceNameTests {
    @Test func `a service's name is the name the reader validated for its entry`() throws {
        let base = try KnowledgeFixture.read()
        let service = try #require(base.services.first)
        let name = ServiceName(service: service)
        #expect(name.text.untrusted == "Example Code Host")
        #expect(name.text.untrusted == service.name.untrusted)
        #expect(SentenceName(service: name).shown == SentenceName(validated: service.name).shown)
    }

    @Test func `the entry a lookup gives names the service the same way`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        #expect(ServiceName(service: match.service) == ServiceName(service: base.services[0]))
    }

    /// The type gives no way to make a name from text outside the package: no conformance that builds one from text,
    /// and no public initializer or factory but the one that takes the reader's entry. The entry itself has no public
    /// initializer, so it comes only from reading a file.
    @Test func `the type has no public way to make a name from text`() throws {
        #expect(!(ServiceName.self is any Decodable.Type))
        #expect(!(ServiceName.self is any ExpressibleByStringLiteral.Type))
        #expect(!(ServiceName.self is any ExpressibleByUnicodeScalarLiteral.Type))
        #expect(!(ServiceName.self is any RawRepresentable.Type))
        #expect(!(ServiceName.self is any LosslessStringConvertible.Type))

        let sources = Repository.root.appending(path: "Packages/SightExplain/Sources/SightExplain")
        let declaring = try SourceScan.files(in: sources).filter { file in
            let text = try SourceScan.code(of: file)
            return text.contains("struct ServiceName") || text.contains("extension ServiceName")
        }
        #expect(declaring.map(\.lastPathComponent) == ["ServiceName.swift"])

        let file = try #require(declaring.first)
        let members = try SourceScan.code(of: file)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                ["public init", "public convenience init", "public static", "public extension", "public func"]
                    .contains { line.hasPrefix($0) }
            }
        #expect(members == [
            "public init(service: DestinationService) {",
            "public static let placeholder = \"<service name>\"",
        ])
    }

    @Test func `the reader's entry has no public initializer, so only a file makes one`() throws {
        let folder = Repository.root.appending(path: "Packages/SightNet/Sources/SightNet")
        for file in try SourceScan.files(in: folder) {
            let text = try SourceScan.code(of: file)
            #expect(!text.contains("extension DestinationService "), "\(file.lastPathComponent)")
            #expect(!text.contains("extension DestinationService:"), "\(file.lastPathComponent)")
        }
        let entry = try SourceScan.code(of: folder.appending(path: "Destinations/DestinationService.swift"))
        #expect(!entry.contains("init("))
        #expect(!entry.contains("Codable"))
    }
}

/// Reads Swift sources from this checkout for the tests that check what a type declares.
enum SourceScan {
    /// Every Swift file under a folder, in a fixed order.
    static func files(in folder: URL) throws -> [URL] {
        let found = try #require(
            FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil),
            "no folder at \(folder.path)"
        )
        let files = found.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        try #require(!files.isEmpty, "no Swift file under \(folder.path)")
        return files.sorted { $0.path < $1.path }
    }

    /// A file's text with its line comments taken out, so that a comment cannot stand for a declaration.
    static func code(of file: URL) throws -> String {
        try String(contentsOf: file, encoding: .utf8)
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }
}

/// A knowledge base file for the tests, read through the real reader with the bundled public suffix list. Its one
/// service and its hosts are made up, under the names reserved for examples (hard rule 8).
enum KnowledgeFixture {
    static let file = """
    {"schema":1,"kind":"destinations","sequence":1,"updated":"2026-12-16","services":[
    {"key":"example-code-host","name":"Example Code Host","owner":"Example Owner","category":"code-hosting",
    "description":"Hosts source code for the examples.","domains":["code.example"],
    "sharedDomains":["pages.code-host.example"],"sources":["https://code.example/docs/network"]}]}
    """

    static func read(suffixes: PublicSuffixList = Suffixes.bundled) throws -> DestinationKnowledgeBase {
        try DestinationKnowledgeBase(decoding: Array(file.utf8), suffixes: suffixes)
    }

    static func host(_ text: String) throws -> HostName {
        try #require(HostName(ObservedString(text)), "not a host name")
    }

    /// The match a host gives, or `nil` when it names no service.
    static func match(_ text: String, in base: DestinationKnowledgeBase) throws -> DestinationMatch? {
        if case let .service(match) = try base.lookUp(host(text)) {
            return match
        }
        return nil
    }
}
