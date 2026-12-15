// SPDX-License-Identifier: Apache-2.0

@testable import S1HostClient
import Testing

/// The host keeps one client; a client's ending clears that client, never a newer one (session 1's second finding on
/// the host).
struct ClientSlotTests {
    final class Client {
        let owner: UInt64

        init(owner: UInt64) {
            self.owner = owner
        }
    }

    @Test func `the client in place is cleared by its own ending`() {
        var slot = ClientSlot<Client>()
        let made = slot.fill(Client.init(owner:))
        #expect(slot.client === made)
        #expect(slot.clear(owner: made.owner) === made)
        #expect(slot.client == nil)
    }

    @Test func `an old client's ending leaves a newer client in place`() {
        var slot = ClientSlot<Client>()
        let old = slot.fill(Client.init(owner:))
        #expect(slot.clear(owner: old.owner) === old)
        let newer = slot.fill(Client.init(owner:))
        // The old connection's invalidation arrives after its interruption let it go and a newer client was made.
        #expect(slot.clear(owner: old.owner) == nil)
        #expect(slot.client === newer)
    }

    @Test func `an old client's ending leaves a client that replaced it in place`() {
        var slot = ClientSlot<Client>()
        let old = slot.fill(Client.init(owner:))
        let newer = slot.fill(Client.init(owner:))
        #expect(slot.clear(owner: old.owner) == nil)
        #expect(slot.client === newer)
    }

    @Test func `a second ending of the same client clears nothing`() {
        var slot = ClientSlot<Client>()
        let made = slot.fill(Client.init(owner:))
        #expect(slot.clear(owner: made.owner) === made)
        #expect(slot.clear(owner: made.owner) == nil)
    }

    @Test func `an empty slot clears nothing`() {
        var slot = ClientSlot<Client>()
        #expect(slot.clear(owner: 0) == nil)
        #expect(slot.clear(owner: 1) == nil)
    }

    @Test func `no number is given twice`() {
        var slot = ClientSlot<Client>()
        var owners: Set<UInt64> = []
        for _ in 0 ..< 100 {
            let made = slot.fill(Client.init(owner:))
            owners.insert(made.owner)
            if made.owner.isMultiple(of: 2) {
                _ = slot.clear(owner: made.owner)
            }
        }
        #expect(owners.count == 100)
    }
}
