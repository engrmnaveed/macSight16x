// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Everything the evaluator reads about one new flow: who is behind it, where it goes and over what.
public struct FlowKey: Sendable, Equatable, Codable {
    /// Who is behind the flow.
    public var actor: FlowActor

    /// Where it goes: its names, sorted into bound and claimed, the remote end and the direction.
    public var destination: FlowDestination

    /// The protocol it runs over.
    public var transport: Transport

    /// Makes a flow key.
    public init(actor: FlowActor, destination: FlowDestination, transport: Transport) {
        self.actor = actor
        self.destination = destination
        self.transport = transport
    }
}
