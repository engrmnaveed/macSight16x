// SPDX-License-Identifier: Apache-2.0

/// One subscriber's place with the provider, held by its stream: when the stream goes, so does the subscriber.
final class Subscription: Sendable {
    enum Stream: Sendable {
        case connections
        case processes
    }

    let provider: SamplingProvider
    let stream: Stream

    init(provider: SamplingProvider, stream: Stream) {
        self.provider = provider
        self.stream = stream
    }

    deinit {
        let provider = provider
        let key = ObjectIdentifier(self)
        Task { await provider.release(key) }
    }
}
