// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// When Sight could have missed a connection, as a day's inputs say (`UnseenTime`). What it makes of a total is in
/// `CoveredTimeTests`.
struct UnseenTimeTests {
    /// A time that goes on is told again whenever it is longer, under the same start, and a day can be told of it in
    /// any order. A shorter account taken for the whole would leave out time in which programs went unread.
    @Test(arguments: [[10.0, 25, 40], [10, 40, 25], [25, 10, 40], [25, 40, 10], [40, 10, 25], [40, 25, 10]])
    func `a time in which programs went unread is as long as its longest account, whatever the order`(
        ends: [Double]
    ) throws {
        let other = 100.0 ... 105
        let inputs = try ends.map { try Marks.gap(0, $0, .lookLimited, stream: .processes) }
            + [Marks.gap(other.lowerBound, other.upperBound, .lookLimited, stream: .processes)]
        let unread = UnseenTime(inputs).unread.sorted { $0.from < $1.from }
        #expect(unread.map(\.from) == [Clock.at(0), Clock.at(other.lowerBound)])
        #expect(unread.map(\.to) == [Clock.at(40), Clock.at(other.upperBound)])
    }
}
