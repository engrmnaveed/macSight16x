// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S1Lab
@testable import S1Shared
import Testing

/// `hold --remote`, against a server of the test's own on 127.0.0.1 and with no TLS: the lab's one real destination is
/// never reached from here.
@Suite(.timeLimit(.minutes(10)))
struct RemoteHoldTests {
    static let msec = Nanoseconds.millisecond
    static let reply = Array("HTTP/1.1 200 OK\r\nMade-Up: yes\r\n\r\n".utf8)

    /// What the server does with one request.
    enum Answer {
        case reply([UInt8])
        case nothing
        case close
    }

    /// Takes one connection and answers its requests, one after the other, then waits for its end. Gives the text of
    /// every request it read.
    static func serve(_ listener: Int32, _ answers: [Answer]) -> [String] {
        let deadline = uptimeNanoseconds() + LabWaits.ceilingNs
        let connection = LoopbackSocket.accept(listener, untilNs: deadline)
        guard connection >= 0 else {
            return []
        }
        defer { close(connection) }
        var requests: [String] = []
        for answer in answers {
            var request = [UInt8](repeating: 0, count: RemoteHold.request.utf8.count)
            // One `wait` is at most 100 ms: it is asked again until the deadline.
            while !LoopbackSocket.wait(connection, for: Int16(POLLIN), untilNs: deadline) {
                guard uptimeNanoseconds() < deadline else {
                    return requests
                }
            }
            let read = recv(connection, &request, request.count, 0)
            guard read > 0 else {
                return requests
            }
            requests.append(String(bytes: request.prefix(read), encoding: .utf8) ?? "not text")
            switch answer {
            case let .reply(bytes): _ = bytes.withUnsafeBytes { Darwin.send(connection, $0.baseAddress, $0.count, 0) }
            case .nothing: break
            case .close: return requests
            }
        }
        _ = LoopbackSocket.receive(connection, count: 1, untilNs: deadline)
        return requests
    }

    /// A short plan of three exchanges. Its limits are only for a run that hangs, unless the test gives one.
    static func plan(exchangeTimeoutNs: UInt64 = LabWaits.ceilingNs) -> Hold.Plan {
        Hold.Plan(
            seconds: 0, durationNs: 200 * msec, paceNs: 100 * msec,
            exchangeTimeoutNs: exchangeTimeoutNs, connectTimeoutNs: LabWaits.ceilingNs
        )
    }

    /// Runs a plan against a server that answers as told.
    static func hold(_ answers: [Answer], plan: Hold.Plan = plan()) async throws -> (HoldConnection, [String]) {
        let listener = try #require(LoopbackSocket.bound(.ipv4, .tcp, port: 0))
        defer { close(listener.descriptor) }
        async let requests = onThread { serve(listener.descriptor, answers) }
        let record = await RemoteHold(plan: plan, connector: .loopback(port: listener.port)).run()
        #expect(record.target == .remote && record.connections.count == 1)
        return try await (#require(record.connections.first), requests)
    }

    @Test func `a connection that is answered each time lives, and only its own bytes are counted`() async throws {
        let (one, requests) = try await Self.hold([.reply(Self.reply), .reply(Self.reply), .reply(Self.reply)])
        #expect(one.outcome == .lived && one.errorCode == nil && one.exchangesPlanned == 3)
        // An overloaded Mac may leave the middle one out.
        #expect(one.exchangesMade == 2 || one.exchangesMade == 3)
        #expect(requests == [String](repeating: RemoteHold.request, count: one.exchangesMade))
        #expect(one.clientSentBytes == UInt64(one.exchangesMade * RemoteHold.request.utf8.count))
        #expect(one.clientReceivedBytes == UInt64(one.exchangesMade * Self.reply.count))
        #expect(one.serverReceivedBytes == nil && one.serverSentBytes == nil && one.otherEndSawClose == nil)
        #expect(one.openNs >= 200 * Self.msec)
    }

    @Test func `a server that closes is told from one that does not answer`() async throws {
        let (closed, _) = try await Self.hold([.reply(Self.reply), .close])
        #expect(closed.exchangesMade == 1)
        #expect(closed.outcome == .closedByPeer || closed.outcome == .failed)
        // The request's bytes are counted when the system says it took them, which a busy machine may say only after
        // the exchange has run out of time. Such a run cannot show the count, so another is made.
        let ceiling = uptimeNanoseconds() + LabWaits.ceilingNs
        var sentBytes: UInt64 = 0
        while sentBytes == 0, uptimeNanoseconds() < ceiling {
            let (silent, _) = try await Self.hold([.nothing], plan: Self.plan(exchangeTimeoutNs: 200 * Self.msec))
            try #require(silent.exchangesMade == 0 && silent.outcome == .stalled && silent.errorCode == nil)
            try #require(silent.clientReceivedBytes == 0)
            sentBytes = silent.clientSentBytes
        }
        #expect(sentBytes == UInt64(RemoteHold.request.utf8.count))
    }

    @Test func `a reply with no end is given up on at its limit`() async throws {
        let endless = [UInt8](repeating: UInt8(ascii: "a"), count: ReplyReader.limit + 100)
        let (one, _) = try await Self.hold([.reply(endless)])
        #expect(one.outcome == .failed && one.errorCode == EMSGSIZE && one.exchangesMade == 0)
        #expect(one.clientReceivedBytes >= UInt64(ReplyReader.limit))
    }

    @Test func `a connection that is refused was never connected, and says why`() async throws {
        // A port that was just given up. Keeping it bound and not listening would not do: macOS then ignores the
        // attempt instead of refusing it. Another test could be given the same number only by a rare chance.
        let listener = try #require(LoopbackSocket.bound(.ipv4, .tcp, port: 0))
        close(listener.descriptor)
        let record = await RemoteHold(plan: Self.plan(), connector: .loopback(port: listener.port)).run()
        let one = try #require(record.connections.first)
        #expect(one.outcome == .notConnected && one.errorCode == ECONNREFUSED && one.exchangesMade == 0)
    }

    @Test func `the request is a HEAD of the fixed host, and says nothing else`() {
        #expect(RemoteHold.request == "HEAD / HTTP/1.1\r\nHost: example.com\r\n\r\n")
    }

    @Test func `the end of a reply is found however it is cut`() {
        for cut in 0 ... Self.reply.count {
            var reader = ReplyReader()
            let first = reader.take(Self.reply[..<cut])
            #expect(first == (cut == Self.reply.count ? .whole : .more), "\(cut)")
            #expect(reader.take(Self.reply[cut...]) == .whole, "\(cut)")
            #expect(reader.count == UInt64(Self.reply.count))
        }
    }

    @Test(arguments: [
        ("a\r\n\r\n", ReplyReader.Step.whole), ("a\r\n\r\r\n\r\n", .whole), ("\r\r\n\r\n", .whole),
        ("a\n\n", .more), ("a\r\n b\r\n", .more), ("a\r\n\r", .more), ("", .more),
    ])
    func `only an empty line ends a reply`(text: String, step: ReplyReader.Step) {
        var reader = ReplyReader()
        #expect(reader.take(text.utf8) == step)
    }

    @Test func `a reply may be as long as its limit and no longer`() {
        let end = Array("\r\n\r\n".utf8)
        var fits = ReplyReader()
        #expect(fits.take([UInt8](repeating: 97, count: ReplyReader.limit - end.count) + end) == .whole)
        var short = ReplyReader()
        #expect(short.take([UInt8](repeating: 97, count: ReplyReader.limit - 1)) == .more)
        #expect(short.take([97]) == .tooLong)
    }
}
