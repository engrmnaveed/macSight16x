// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore

/// A made-up day with many connections: most of a browser's, each to an address of its own and all to one host, among
/// another app's, each to its own address too. The addresses come in no order, and each connection is opened in one
/// batch and ended, with more to its row, in a later one, so that the pages of the tables and of their indexes split,
/// are packed again and are freed as those of a real day are. A day written in order leaves far fewer stray copies.
struct LongDay {
    /// How the store comes to keep where the browser went.
    enum Browser {
        /// It is taken for any other app until a scrub names it.
        case knownLate

        /// Each of its connections is opened as a helper's, provisionally, and revised to the browser before its end.
        case revised

        /// They are a copy of its helper's, whose signature nobody read. It connects for macOS, and so does the other.
        case unread
    }

    /// The browser's own host name, and the middle of it. Of what is deleted without care the first bytes are lost and
    /// the rest stays, so a search looks for a part.
    static let host = "xkq7-only-the-browser-reached-this.example.net"
    private static let hostPart = Data("only-the-browser-reached".utf8)

    /// The last eight bytes of every address only the browser reached.
    private static let addressPart = Data([0x5A, 0xC3, 0x91, 0x7E, 0xB4, 0x2D, 0xF6, 0x18])

    /// How many batches a connection stays open for.
    private static let openFor = 2

    let fixture: FlowStoreFixture
    let kind: Browser
    let browser: FlowAttribution
    let helper: FlowAttribution
    let other: FlowAttribution

    /// How many days after the browser's the other app's connections are, for one of the two to grow old first.
    let othersLater: Double

    init(_ fixture: FlowStoreFixture, _ kind: Browser = .knownLate, othersLater: Double = 0) throws {
        self.fixture = fixture
        self.kind = kind
        self.othersLater = othersLater
        let process = try Made.process(4242)
        helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        guard kind != .unread else {
            (browser, other) = try (MadeProgram.copyUnread.forSystem(4242), MadeProgram.tool.forSystem(5000))
            return
        }
        browser = try Made.app(
            "/Applications/Browser.app",
            process: process,
            joinFlags: kind == .revised ? .revised : []
        )
        other = try Made.app("/Applications/Other.app", process: Made.process(5000))
    }

    // MARK: - What it writes

    /// One connection in five is the other app's.
    static func isBrowser(_ number: Int) -> Bool {
        number % 5 != 0
    }

    /// The address of a connection's far end, under 2001:db8::/32. Numbers next to each other are far apart.
    static func address(_ number: Int) -> InternetAddress {
        let spread = UInt32(truncatingIfNeeded: number) &* 2_654_435_761
        let own = withUnsafeBytes(of: spread.bigEndian, Array.init)
        let last = isBrowser(number) ? addressPart : Data([0, 0, 0, 0, 0, 0, 0, 1])
        return InternetAddress(octets: [0x20, 0x01, 0x0D, 0xB8] + own + last) ?? .ipv4(203, 0, 113, 1)
    }

    /// The batches that open and end some connections, in order, each opening a number of them. The last ends what is
    /// still open.
    func batches(_ count: Int, opening size: Int = 250) throws -> [FlowBatch] {
        let opening = stride(from: 0, to: count, by: size).map { $0 ..< min($0 + size, count) }
        return try (0 ..< opening.count + Self.openFor).map { index in
            let ended = index >= Self.openFor ? opening[index - Self.openFor] : 0 ..< 0
            let opened = index < opening.count ? opening[index] : 0 ..< 0
            return try FlowBatch(changes: ended.flatMap(ending)
                + opened.map { try flow($0, isEnded: false).opened(fixture.exact) })
        }
    }

    private func ending(_ number: Int) throws -> [FlowChange] {
        let flow = try flow(number, isEnded: true)
        guard kind == .revised, Self.isBrowser(number) else { return try [flow.updated()] }
        return try [flow.revised(browser, keepsFarEnd: false), flow.updated(farEndNotKept: true)]
    }

    private func flow(_ number: Int, isEnded: Bool) throws -> MadeFlow {
        let isBrowser = Self.isBrowser(number)
        var flow = try MadeFlow.exact(1, isBrowser ? (kind == .revised ? helper : browser) : other)
        let own = withUnsafeBytes(of: UInt64(number).bigEndian, Array.init)
        flow.identifier = ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, own[0] | 0x80, own[1], own[2], own[3], own[4], own[5], own[6], own[7]
        )))
        flow.firstSeen = Double(number) + (isBrowser ? 0 : othersLater * 86400)
        flow.lastSeen = flow.firstSeen
        flow.remote = .known(Endpoint(address: Self.address(number), port: 443))
        if isBrowser {
            flow.hostName = .known(ObservedHostName(name: ObservedString(Self.host), source: .flow))
        }
        if isEnded {
            flow.lastSeen += 600
            flow.bytes = .known(ByteCounts(sent: 5_000_000_000, received: 700_000_000_000))
            flow.end = try FlowEnd(time: Made.time(flow.lastSeen), isExact: true, isInsideGap: false)
        }
        return flow
    }

    // MARK: - What the files hold

    /// How often a part of the browser's host name, and of its addresses, stands in a file.
    struct Copies: Equatable {
        var hosts = 0
        var addresses = 0

        static let none = Copies()
    }

    /// The copies in the database's file and in its log, read as bytes.
    static func copies(in fixture: FlowStoreFixture) throws -> (file: Copies, log: Copies) {
        try copies(in: fixture.flows.database.url)
    }

    static func copies(in database: URL) throws -> (file: Copies, log: Copies) {
        let path = database.path(percentEncoded: false)
        return try (copies(at: path), copies(at: path + "-wal"))
    }

    private static func copies(at path: String) throws -> Copies {
        let data = try Data(contentsOf: URL(filePath: path))
        func count(_ part: Data) -> Int {
            var found = 0
            var from = data.startIndex
            while let range = data.range(of: part, in: from ..< data.endIndex) {
                found += 1
                from = range.upperBound
            }
            return found
        }
        return Copies(hosts: count(hostPart), addresses: count(addressPart))
    }
}
