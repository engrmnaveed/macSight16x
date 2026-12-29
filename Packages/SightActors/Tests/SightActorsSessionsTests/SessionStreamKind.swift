// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions

/// The seeded streams the engine is held to the reference model over, by what is drawn often in them.
enum SessionStreamKind: CaseIterable {
    case usual
    /// Many programs are read late.
    case readLate
    /// The subscriber loses one to four moments each time it falls behind.
    case losingMoments

    var histories: [SessionStreamHistory] {
        switch self {
        case .usual: SessionEnginePropertyTests.histories
        case .readLate: SessionEnginePropertyTests.lateHistories
        case .losingMoments: SessionEnginePropertyTests.losingHistories
        }
    }

    /// What a share of them must reach.
    var hardCases: [String] {
        switch self {
        case .usual: SessionStreamHistory.hardCases
        case .readLate: PastWalks.cases + [WeakerForm.Case.letGo.rawValue]
        case .losingMoments: ["several moments lost at once", "a session ended", "a second opening"]
        }
    }

    /// How many streams must reach each. The rarest of a program read late comes in about 6 of 100, so 100 other seeds
    /// than the usual ones may well have only 3.
    var enough: Int {
        min(5, histories.count / (self == .usual ? 20 : 50))
    }
}

extension SessionEnginePropertyTests {
    /// One for every three of the usual streams, of the same seeds.
    static let losingHistories = seeds(oneIn: 3).map { SessionStreamHistory(seed: $0, lostMoments: 1 ... 4) }
}
