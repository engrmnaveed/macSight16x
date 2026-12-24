// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import GRDB
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A knowledge base made up for the tests: one service with a domain of its own and one it shares with its customers.
enum MadeServices {
    static let service = "example-code-host"
    static let ownHost = "www.code-host.example"
    static let sharedHost = "someone.code-host-pages.example"

    static let classifier = DestinationClassifier(try! knowledge(of: service))

    /// The knowledge base of a later day, in which the service's domain is another's.
    static let laterClassifier = DestinationClassifier(try! knowledge(of: "example-later"))

    /// The key of a host bound to a connection, as a later tier writes it.
    static func key(_ host: String) throws -> DestinationKey {
        try DestinationKey(bytes: [0x03] + Array(host.utf8))
    }

    private static func knowledge(of key: String) throws -> DestinationKnowledgeBase {
        let file = """
        {"schema":1,"kind":"destinations","sequence":5,"updated":"2026-12-16","services":[{"key":"\(key)",\
        "name":"Example Code Host","owner":"Example Owner","category":"code-hosting",\
        "description":"Made up for tests.","domains":["code-host.example"],\
        "sharedDomains":["code-host-pages.example"],"sources":["https://example.test/n"]}]}
        """
        return try DestinationKnowledgeBase(decoding: Array(file.utf8), suffixes: suffixes)
    }

    /// The public suffix list the app bundles, with the digest of its bytes.
    static let suffixes: PublicSuffixList = {
        let bytes = bundled("Resources/Registry/public_suffix_list.dat")
        return PublicSuffixList(bundled: bytes, sha256: Array(SHA256.hash(data: bytes)))
    }()

    /// The bytes of a file of this checkout. A test for which it is not there fails.
    static func bundled(_ path: String) -> [UInt8] {
        var root = URL(filePath: #filePath)
        for _ in 0 ..< 6 {
            root.deleteLastPathComponent()
        }
        do {
            return try Array(Data(contentsOf: root.appending(path: path)))
        } catch {
            Issue.record(error, "\(path) could not be read")
            return []
        }
    }
}

extension FlowStore {
    /// A store that knows the made-up service.
    init(
        database: SightDatabase,
        clock: any Clock<Duration> = ContinuousClock(),
        rebuild: @escaping SightDatabase.Rebuild = SightDatabase.rebuild,
        room: DiskRoom? = nil
    ) {
        self.init(database: database, classifier: MadeServices.classifier, clock: clock, rebuild: rebuild, room: room)
    }
}

extension FlowWriter {
    /// A writer that knows the made-up service.
    init(_ connection: Database, memory: FlowMemory) throws {
        try self.init(connection, memory: memory, classifier: MadeServices.classifier)
    }
}
