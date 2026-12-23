// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1HostClient
@testable import S1Shared
import Testing

/// The host's XPC client on its error paths, with no filter: a connection to a Mach service name that nothing
/// registers. XPC then calls the proxy's error handler and the connection's invalidation handler on its own queue, as
/// it did in session 1 when the host stopped with a trap. Each call must end in its failure value, delivered on the
/// main actor, and the process must go on.
@MainActor
@Suite(.timeLimit(.minutes(10)))
struct FilterClientTests {
    /// A service name in the documentation domain, which no process on any Mac registers.
    static let absentService = "org.example.s1-tests.absent"
    /// Fixed text that names no team; the connection is never formed, so the requirement is never met or tested.
    static let requirement = #"anchor apple generic and identifier "org.example.s1-tests.absent""#

    /// A client whose endings are collected, in order, as they reach the main actor.
    private static func client() -> (FilterClient, AsyncStream<HostEventKind>) {
        let (endings, sink) = AsyncStream.makeStream(of: HostEventKind.self)
        let client = FilterClient(serviceName: absentService, requirement: requirement) { ending in
            MainActor.assertIsolated("the client called its ending off the main actor")
            sink.yield(ending)
        }
        return (client, endings)
    }

    private static func invalidation(in endings: AsyncStream<HostEventKind>) async -> Bool {
        for await ending in endings where ending == .connectionInvalidated {
            return true
        }
        return false
    }

    @Test func `reset counters to a service that does not exist delivers false, and does not trap`() async {
        let (client, endings) = Self.client()
        let result = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            client.resetCounters { done in
                MainActor.assertIsolated("the reply was delivered off the main actor")
                answer.resume(returning: done)
            }
        }
        #expect(result == false)
        #expect(await Self.invalidation(in: endings))
    }

    @Test func `a snapshot from a service that does not exist delivers nothing, and does not trap`() async {
        let (client, endings) = Self.client()
        let result = await withCheckedContinuation { (answer: CheckedContinuation<Data?, Never>) in
            client.snapshot { data in
                MainActor.assertIsolated("the reply was delivered off the main actor")
                answer.resume(returning: data)
            }
        }
        #expect(result == nil)
        #expect(await Self.invalidation(in: endings))
    }

    @Test func `marking a scenario at a service that does not exist delivers false, and does not trap`() async {
        let (client, endings) = Self.client()
        let result = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            client.mark(.idle) { done in
                MainActor.assertIsolated("the reply was delivered off the main actor")
                answer.resume(returning: done)
            }
        }
        #expect(result == false)
        #expect(await Self.invalidation(in: endings))
    }

    @Test func `setting a data mode at a service that does not exist delivers false, and does not trap`() async {
        let (client, endings) = Self.client()
        let result = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            client.setMode(.outbound256KiB, scope: .labPort) { done in
                MainActor.assertIsolated("the reply was delivered off the main actor")
                answer.resume(returning: done)
            }
        }
        #expect(result == false)
        #expect(await Self.invalidation(in: endings))
    }

    @Test func `the loopback rules switched at a service that does not exist deliver false, and do not trap`() async {
        let (client, endings) = Self.client()
        let result = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            client.setLoopbackRules(false) { done in
                MainActor.assertIsolated("the reply was delivered off the main actor")
                answer.resume(returning: done)
            }
        }
        #expect(result == false)
        #expect(await Self.invalidation(in: endings))
    }

    @Test func `a second message on a connection that has failed also delivers false`() async {
        let (client, _) = Self.client()
        for _ in 0 ..< 2 {
            let result = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
                client.resetCounters { answer.resume(returning: $0) }
            }
            #expect(result == false)
        }
    }

    @Test func `closing a client reports its invalidation`() async {
        let (client, endings) = Self.client()
        client.close()
        #expect(await Self.invalidation(in: endings))
    }
}
