// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A gap read from vitals history. Its times still tell where readings may be missing even when the version
/// reading the history does not know the reason.
public struct RecordedGap: Sendable, Hashable {
    public let from: Date
    public let to: Date
    public let reason: Observed<GapReason>

    /// An unknown reason can never vouch for a quiet stretch.
    public var mayHaveMissed: Bool {
        reason.map(\.mayHaveMissed) != .known(false)
    }

    /// Makes a recorded gap only for an ordered pair of finite times.
    public init?(from: Date, to: Date, reason: Observed<GapReason>) {
        guard from.timeIntervalSince1970.isFinite, to.timeIntervalSince1970.isFinite, from <= to else { return nil }
        self.from = from
        self.to = to
        self.reason = reason
    }

    /// Records a gap as the sampler gave it.
    public init?(_ gap: ObservationGap) {
        self.init(from: gap.from, to: gap.to, reason: .known(gap.reason))
    }
}

extension RecordedGap: Codable {
    private enum CodingKeys: String, CodingKey {
        case from
        case to
        case reason
    }

    /// Histories encoded with ObservationGap hold a plain string. Forget an unfamiliar name on the way in.
    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let reason: Observed<GapReason> = if let name = try? fields.decode(String.self, forKey: .reason) {
            GapReason(rawValue: name).map(Observed.known) ?? .unknown(.notReported)
        } else {
            try fields.decode(Observed<GapReason>.self, forKey: .reason)
        }
        guard let gap = try RecordedGap(
            from: fields.decode(Date.self, forKey: .from),
            to: fields.decode(Date.self, forKey: .to),
            reason: reason
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .to, in: fields, debugDescription: "A gap needs two finite times in order."
            )
        }
        self = gap
    }

    /// Keep the original form for known gaps. Encode only the state of an unknown reason.
    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(from, forKey: .from)
        try fields.encode(to, forKey: .to)
        if case let .known(value) = reason {
            try fields.encode(value, forKey: .reason)
        } else {
            try fields.encode(reason, forKey: .reason)
        }
    }
}
