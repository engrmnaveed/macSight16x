// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import Synchronization

/// What a made-up server gives out: a list of versions, and the file of the new one, which never comes whole.
struct MadeUpAnswers: Sendable {
    let list: @Sendable (MadeUpLists) -> LoopbackServer.Answer
    var newVersion = LoopbackServer.Answer.never

    /// The list names the version that asks.
    static let same = MadeUpAnswers { .init(body: $0.same) }
    /// The list names a newer one.
    static let newer = MadeUpAnswers { .init(body: $0.newer) }
    /// The list names a newer one, and the half of that is given out.
    static let halfOfNewer = MadeUpAnswers(
        list: newer.list, newVersion: .init(body: Data(count: Int(newVersionLength / 2)), claims: Int(newVersionLength))
    )

    /// A list for each request, one after the other, and the last one from then on.
    static func inTurn(_ lists: [@Sendable (MadeUpLists) -> Data]) -> MadeUpAnswers {
        let requests = Counter()
        return MadeUpAnswers { .init(body: lists[min(requests.next(), lists.count - 1)]($0)) }
    }

    /// Counts from 0, for a server that is asked from any thread.
    private final class Counter: Sendable {
        private let count = Mutex(0)

        func next() -> Int {
            count.withLock { count in
                defer { count += 1 }
                return count
            }
        }
    }

    /// How long the new version would be, in bytes. A few bytes alone would not be told of before the end.
    static let newVersionLength: Int64 = 2_000_000
}

/// Answers that are no list of versions to believe, each with what the person is told.
enum WrongAnswer: CaseIterable {
    case unsigned, anotherKey, oneByteChanged, nothingToRead, notThere, neverWhole

    var answers: MadeUpAnswers {
        switch self {
        case .unsigned: .init { _ in .init(body: MadeUpLists.list(version: "1.0.1", build: "4")) }
        case .anotherKey: .init { _ in .init(body: MadeUpLists().newer) }
        case .oneByteChanged: .init { .init(body: Self.changed($0.newer)) }
        case .nothingToRead: .init { .init(body: $0.signed(Data("no list of versions\n".utf8))) }
        case .notThere: .init { _ in .init(status: "404 Not Found") }
        case .neverWhole: .init { .init(body: $0.newer, claims: 100_000) }
        }
    }

    var fault: UpdateFault {
        switch self {
        case .unsigned, .anotherKey, .oneByteChanged: .listNotSigned
        case .nothingToRead, .notThere, .neverWhole: .noAnswer
        }
    }

    /// The build number of the release that is offered, one higher.
    private static func changed(_ list: Data) -> Data {
        let text = String(bytes: list, encoding: .utf8) ?? ""
        return Data(text.replacing(">4<", with: ">5<").utf8)
    }
}
