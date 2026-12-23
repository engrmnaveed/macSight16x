// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPolicy
import Testing

/// Decoded signals are believed only where the evaluator could have given them (policy-engine §4): they are said to a
/// person as facts.
@Suite("Flow signals: what is decoded")
struct FlowSignalsCodingTests {
    /// A flow of which nothing was noticed, in its coded form, with some values changed; `nil` takes one away.
    static func decode(_ changes: [String: Any?]) throws -> FlowSignals {
        var coded: [String: Any] = [
            "newForActor": "notNew", "newForMac": "notNew", "historyIsWhole": true, "movesDataOut": false,
            "sentBytes": ["known": 0], "isAway": false,
        ]
        for (key, value) in changes {
            coded[key] = value
        }
        return try JSONDecoder().decode(FlowSignals.self, from: JSONSerialization.data(withJSONObject: coded))
    }

    static func upload(_ bytes: Int, overUsual: Bool = false, overSize: Bool = false) -> [String: Any] {
        ["bytes": bytes, "isOverKnownUsual": overUsual, "isOverSizeLimit": overSize]
    }

    static func isRefused(_ changes: [String: Any?]) -> Bool {
        do {
            _ = try decode(changes)
            return false
        } catch DecodingError.dataCorrupted {
            return true
        } catch {
            return false
        }
    }

    @Test func `signals that fit together are read as they are`() throws {
        #expect(try Self.decode([:]).kinds == [])
        #expect(try Self.decode(["newForActor": "new"]).kinds == [.newForActor])
        #expect(try Self.decode(["newForActor": "new", "newForMac": "new"]).kinds == [.newForActor, .newForMac])
        #expect(try Self.decode(["newForActor": "notKnown", "newForMac": "new"]).kinds == [.newForMac])
        #expect(try Self.decode(["newForActor": "notKnown", "newForMac": "notKnown"]).kinds == [])
        #expect(try Self.decode(["unusualPort": 1, "localDevices": 10]).kinds == [.unusualPort, .manyLocalDevices])
        #expect(try Self.decode(["unrecognized": "ownerNotCertain"]).unrecognized == .ownerNotCertain)
        #expect(try Self.decode(["lowering": "codeHosting"]).kinds == [.lowersScore])
        #expect(try Self.decode(["sentBytes": ["unknown": "notReported"]]).upload == nil)
    }

    @Test func `newness for the actor and for the Mac must agree`() {
        #expect(Self.isRefused(["newForMac": "new"]))
        #expect(Self.isRefused(["newForMac": "notKnown"]))
        // Its own name, contradicted, was reached on this Mac and not by the actor, and the address is not known.
        #expect(!Self.isRefused(["newForActor": "new", "newForMac": "notKnown"]))
    }

    @Test(arguments: [0, 80, 443])
    func `a standard port or none is never an unusual one`(_ port: Int) {
        #expect(Self.isRefused(["unusualPort": port]))
    }

    @Test(arguments: [-4, 0, 9])
    func `fewer devices than are many are never many`(_ count: Int) {
        #expect(Self.isRefused(["localDevices": count]))
    }

    @Test func `a destination nobody recognizes never lowers the score`() {
        for reason in Unrecognized.allCases {
            #expect(Self.isRefused(["unrecognized": reason.rawValue, "lowering": "modelProvider"]))
        }
    }

    @Test func `an upload is the bytes that were sent, over a limit that it is over`() throws {
        let new = ["newForActor": "new"]
        func sent(_ bytes: Int, _ upload: [String: Any]?, new isNew: Bool = false) -> [String: Any?] {
            var changes: [String: Any?] = ["sentBytes": ["known": bytes], "upload": upload]
            changes.merge(isNew ? new : [:]) { $1 }
            return changes
        }
        let large = 10_000_001
        #expect(try Self.decode(sent(large, Self.upload(large, overSize: true))).upload?.isOverSizeLimit == true)
        #expect(try Self.decode(sent(5, Self.upload(5, overUsual: true), new: true)).upload?.isOverKnownUsual == true)
        #expect(try Self.decode(sent(5, Self.upload(5), new: true)).upload?.bytes == 5)
        // Not the bytes that were sent, or none sent, or not known how many.
        #expect(Self.isRefused(sent(large, Self.upload(large + 1, overSize: true))))
        #expect(Self.isRefused(sent(0, Self.upload(0, overUsual: true), new: true)))
        let notKnown: [String: Any?] = ["sentBytes": ["unknown": "notReported"], "newForActor": "new"]
        #expect(Self.isRefused(notKnown.merging(["upload": Self.upload(5)]) { $1 }))
        // The size limit misstated, or left unsaid.
        #expect(Self.isRefused(sent(large, Self.upload(large, overUsual: true), new: true)))
        #expect(Self.isRefused(sent(5, Self.upload(5, overSize: true))))
        #expect(Self.isRefused(sent(large, nil)))
        // Under the size limit, or compared with the usual, only to a destination new for the actor.
        #expect(Self.isRefused(sent(5, Self.upload(5))))
        #expect(Self.isRefused(sent(large, Self.upload(large, overUsual: true, overSize: true))))
    }
}
