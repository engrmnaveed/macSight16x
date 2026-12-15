// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// The list of allowed events is the spike's seven notification kinds, each subscribed by exactly one client.
struct AllowedEventsTests {
    @Test func `the allowed kinds are the spike's seven, and no other`() {
        #expect(EventKind.ordered.map(\.rawValue) == [
            "processStart", "fork", "processEnd", "permissionChange", "startupItemAdded", "startupItemRemoved",
            "fileOpen",
        ])
    }

    @Test func `the process client takes six kinds and the file client one, with no kind in both`() {
        #expect(AllowedEvents.processes == [
            .processStart, .fork, .processEnd, .permissionChange, .startupItemAdded, .startupItemRemoved,
        ])
        #expect(AllowedEvents.files == [.fileOpen])
        #expect(Set(AllowedEvents.processes).isDisjoint(with: AllowedEvents.files))
        #expect(Set(AllowedEvents.processes + AllowedEvents.files) == Set(EventKind.ordered))
    }

    @Test func `each kind names the client whose list holds it`() {
        for client in ClientRole.ordered {
            for kind in client.kinds {
                #expect(kind.client == client, "\(kind)")
            }
        }
    }

    @Test(arguments: [
        (UInt32(0), false, false),
        (1, false, false),
        (2, true, false),
        (3, true, false),
        (4, true, true),
        (12, true, true)
    ])
    func `a sequence number is read only from a version that carries it`(version: UInt32, kind: Bool, client: Bool) {
        #expect(SequenceFields.hasKindSequence(version: version) == kind)
        #expect(SequenceFields.hasClientSequence(version: version) == client)
    }
}
