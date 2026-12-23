// SPDX-License-Identifier: Apache-2.0

import SightNet
@testable import SightSampling
import Testing

/// The provider's subscribers as they go: a stream whose task is cancelled ends, and the provider keeps nothing for it.
extension SamplingProviderTests {
    @Test func `a stream ends when its task is cancelled, and its subscriber is forgotten`() async {
        let provider = Setup().provider
        let taken = WatchedState(0)
        let task = Task {
            let events: AsyncStream<ConnectionEvent> = provider.events()
            for await _ in events {
                taken.update { $0 += 1 }
            }
        }
        #expect(await taken.wait { $0 == 1 })
        #expect(await provider.subscriberCount == 1)
        task.cancel()
        #expect(await value(of: task) != nil)
        // The opening's marker, and nothing after: no look ran.
        #expect(taken.now == 1)
        #expect(await provider.waitUntilNobodySubscribes())
    }

    @Test func `a subscriber that waits for its next event is let go when its task is cancelled`() async {
        let provider = Setup().provider
        let subscriber = await provider.startSubscriber()
        #expect(await provider.subscriberCount == 1)
        subscriber.cancel()
        // The opening's marker, and nothing after: no look ran.
        #expect(await value(of: subscriber) == 1)
    }
}

private extension SamplingProvider {
    /// Starts a subscriber that takes events until there are no more, and returns once it waits for its next: an
    /// immediate task runs where it is started, here on the provider, as far as its first wait.
    func startSubscriber() -> Task<Int, Never> {
        let subscription = Subscription(provider: self, stream: .connections)
        return Task.immediate {
            var count = 0
            while await self.nextConnectionEvent(for: subscription) != nil {
                count += 1
            }
            return count
        }
    }

    /// Waits until the provider holds no buffer for anyone; `false` when the test is cancelled first. A stream that
    /// goes tells the provider in a task of its own, which nothing outside can wait for, so this asks again every
    /// millisecond. What ends it is the provider or the suite's ceiling, never a number of tries.
    func waitUntilNobodySubscribes() async -> Bool {
        while subscriberCount > 0 {
            do {
                try await Task.sleep(for: .milliseconds(1))
            } catch {
                return false
            }
        }
        return true
    }
}
