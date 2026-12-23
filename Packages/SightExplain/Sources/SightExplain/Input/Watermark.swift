// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// How far each stream has been read, and the time it is now, both given by the caller.
///
/// Quiet is never assumed: a stream is quiet for a while only when it has been read through that moment and no gap lies
/// between. A sentence never reads the clock itself, so the same inputs and watermark give the same sentences. A stream
/// that has not been read stays unknown: never the start of time.
public struct Watermark: Sendable, Equatable {
    /// The moment through which the connection stream has been read, or why it has not.
    public let connections: Observed<Date>

    /// The moment through which the process stream has been read, or why it has not.
    public let processes: Observed<Date>

    /// The time now, as the caller gives it.
    public let now: Date

    /// Makes a watermark.
    public init(connections: Observed<Date>, processes: Observed<Date>, now: Date) {
        self.connections = connections
        self.processes = processes
        self.now = now
    }

    /// The moment through which everything that has been read was read: the earliest of now and of how far each stream
    /// was. A length of time that ends "now" ends here, since nothing past it was seen. A stream that has not been read
    /// has no part in it.
    public var readThrough: Date {
        [connections, processes].reduce(now) { earliest, through in
            if case let .known(moment) = through {
                min(earliest, moment)
            } else {
                earliest
            }
        }
    }

    /// The moment through which a stream has been read, or why it has not.
    public func observedThrough(_ stream: StreamKind) -> Observed<Date> {
        switch stream {
        case .connections: connections
        case .processes: processes
        }
    }
}
