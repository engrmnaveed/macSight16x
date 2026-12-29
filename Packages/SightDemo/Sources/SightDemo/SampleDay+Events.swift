// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightNet

/// A read of a thing a person keeps secret, as the sample day states it: demo mode watches no files (M5), so who read
/// what, and when, is data, as who made each connection is. It holds a kind of thing and never a path or a value (hard
/// rule 5).
struct SampleRead: Equatable {
    /// The name of the actor that read it, as `SampleDay.actorRows` has it.
    let actor: String
    /// The session it read it in, by the part its first process plays there.
    let session: SampleProcess
    /// What it read.
    let thing: SensitiveThing
    /// When, in seconds from midnight of the sample day.
    let time: Int
}

/// A connection made by a program of another account on this Mac, as the sample day states it (`../decisions.md` #62
/// a). It is recorded with its address alone and no site name, shown as another account's wherever it appears, and
/// never alerted on or stopped for that. The program and its name are made up: nothing here is read from this Mac.
struct SampleOtherAccountConnection {
    /// The program's name, a made-up one of one word.
    let program: String
    /// Its far end: a documentation address.
    let remote: Endpoint
    /// When it started and when it ended, in seconds from midnight of the sample day.
    let start: Int
    let end: Int
    /// What it carried each way, in bytes.
    let sent: UInt64
    let received: UInt64
}

extension SampleDay {
    /// The copy guide's read of the credentials file: Claude Code read its AWS credentials at 09:39:55, 12 seconds
    /// before the hold at 09:40:07 (§8, "The hold, in full"), and the guide's timeline has it at 09:39.
    static let reads: [SampleRead] = [
        SampleRead(actor: "Claude Code", session: .claudeCode, thing: .awsCredentials, time: at(9, 39, 55)),
    ]

    /// Another account's connection, between 09:41 and 09:58 on the guide's timeline, where no line of its own is
    /// printed (the guide's rows are kept in order; `ActivityDemoTests`). Its address is in the documentation range
    /// the guide's unrecognized destinations use, and it is on no list: no knowledge base, no scope.
    static let otherAccountConnections: [SampleOtherAccountConnection] = [
        SampleOtherAccountConnection(
            program: "sync-helper",
            remote: Endpoint(address: .ipv4(192, 0, 2, 17), port: 443),
            start: at(9, 48, 10),
            end: at(9, 48, 13),
            sent: 12000,
            received: 48000
        ),
    ]
}
