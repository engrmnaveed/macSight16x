// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import Testing

/// One object can serve both seams, as a sampler that reads processes and sockets in one look would. Attention is
/// kept per seam, and the provider looks at the two combined. This package's tests are where both seams can be
/// imported together.
struct ProviderSeamsTests {
    static let agent = ProcessKey(pid: 4242, startMicroseconds: 1_795_999_000_000_000)
    static let tool = ProcessKey(pid: 4243, startMicroseconds: 1_795_999_000_100_000)

    @Test func `one caller cannot lower what the other asked for`() async {
        let sampler = BothSeamsShaped()
        await sampler.setConnectionAttention(Attention(isWatched: true, focus: [Self.agent]))
        await sampler.setProcessAttention(.background)
        await sampler.look()
        #expect(await sampler.attention == Attention(isWatched: true, focus: [Self.agent]))

        await sampler.setProcessAttention(Attention(isWatched: false, focus: [Self.tool]))
        await sampler.look()
        #expect(await sampler.attention == Attention(isWatched: true, focus: [Self.agent, Self.tool]))

        await sampler.setConnectionAttention(.background)
        await sampler.look()
        #expect(await sampler.attention == Attention(isWatched: false, focus: [Self.tool]))
    }

    @Test func `attention from either seam waits for the next look`() async {
        let sampler = BothSeamsShaped()
        await sampler.setProcessAttention(Attention(isWatched: true, focus: [Self.agent]))
        #expect(await sampler.attention == .background)
        #expect(await (sampler.capabilities() as ProcessCapabilities).interval == .seconds(5))
        await sampler.look()
        #expect(await (sampler.capabilities() as ProcessCapabilities).interval == .seconds(1))
        #expect(await (sampler.capabilities() as ProviderCapabilities).interval == .seconds(1))
    }

    @Test func `code above each seam reaches the one object through its own protocol`() async {
        let sampler = BothSeamsShaped()
        let connections: any ConnectionProvider = sampler
        let processes: any ProcessProvider = sampler
        await connections.setConnectionAttention(Attention(isWatched: false, focus: [Self.agent]))
        await processes.setProcessAttention(Attention(isWatched: true, focus: []))
        await sampler.look()
        #expect(await sampler.attention == Attention(isWatched: true, focus: [Self.agent]))
        #expect(await connections.capabilities().provider == .sampling)
        #expect(await processes.capabilities().provider == .sampling)
    }
}

/// Shaped like a sampler that serves both seams: it keeps what each seam asked for, and adopts the two combined at
/// the start of each look.
private actor BothSeamsShaped: ConnectionProvider, ProcessProvider {
    private var askedForConnections = Attention.background
    private var askedForProcesses = Attention.background

    /// The attention in force since the last look began.
    private(set) var attention = Attention.background

    func capabilities() -> ProviderCapabilities {
        var capabilities = ProviderCapabilities.sampling
        capabilities.interval = attention.isWatched ? .seconds(1) : .seconds(5)
        return capabilities
    }

    func capabilities() -> ProcessCapabilities {
        var capabilities = ProcessCapabilities.sampling
        capabilities.interval = attention.isWatched ? .seconds(1) : .seconds(5)
        return capabilities
    }

    nonisolated func events() -> AsyncStream<ConnectionEvent> {
        AsyncStream { $0.finish() }
    }

    nonisolated func events() -> AsyncStream<ProcessEvent> {
        AsyncStream { $0.finish() }
    }

    func setConnectionAttention(_ attention: Attention) {
        askedForConnections = attention
    }

    func setProcessAttention(_ attention: Attention) {
        askedForProcesses = attention
    }

    /// The start of a look: what both seams asked for, combined.
    func look() {
        attention = askedForConnections.combined(with: askedForProcesses)
    }
}
