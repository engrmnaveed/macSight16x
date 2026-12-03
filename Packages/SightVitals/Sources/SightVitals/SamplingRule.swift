// SPDX-License-Identifier: Apache-2.0

/// How often a source asks to be read: while someone is looking at it, and otherwise.
///
/// Intervals are whole seconds, because the sampler reads on a one-second grid. A rule is never faster than
/// `standard` and never slower than `longestInterval`: an interval is cut to an hour, rounded up to whole seconds,
/// then raised to at least one second while watched and at least five seconds otherwise, and the interval otherwise
/// is never shorter than the one while watched.
public struct SamplingRule: Sendable, Hashable {
    /// Every second while watched, every five seconds otherwise.
    public static let standard = SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(5))

    /// The shortest interval while someone is looking at a source.
    public static let shortestWhileWatched: Duration = .seconds(1)

    /// The shortest interval while nobody is looking at a source.
    public static let shortestOtherwise: Duration = .seconds(5)

    /// The longest interval of any rule.
    public static let longestInterval: Duration = .seconds(3600)

    /// The time between two reads while someone is looking at the source.
    public let whileWatched: Duration

    /// The time between two reads while nobody is looking at it, or `nil` when it is not read then.
    public let otherwise: Duration?

    /// Makes a rule, cut, rounded and raised as the type describes.
    public init(whileWatched: Duration, otherwise: Duration?) {
        let watched = Self.wholeSeconds(whileWatched, atLeast: Self.shortestWhileWatched)
        self.whileWatched = watched
        self.otherwise = otherwise.map { max(Self.wholeSeconds($0, atLeast: Self.shortestOtherwise), watched) }
    }

    /// An interval cut to `longestInterval` before anything else, so no duration, however made, can overflow later.
    private static func wholeSeconds(_ interval: Duration, atLeast shortest: Duration) -> Duration {
        let cut = min(max(interval, .zero), longestInterval)
        return max(cut.roundedUpToWholeSeconds, shortest)
    }

    /// The interval in force, or `nil` when the source is not read in that state.
    public func interval(isWatched: Bool) -> Duration? {
        isWatched ? whileWatched : otherwise
    }

    /// The interval in force, in whole seconds.
    func intervalSeconds(isWatched: Bool) -> Int64? {
        interval(isWatched: isWatched).map(\.components.seconds)
    }
}

extension SamplingRule: Codable {
    private enum CodingKeys: String, CodingKey {
        case whileWatched
        case otherwise
    }

    /// Decodes a rule and rounds and raises it as `init(whileWatched:otherwise:)` does.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            whileWatched: container.decode(Duration.self, forKey: .whileWatched),
            otherwise: container.decodeIfPresent(Duration.self, forKey: .otherwise)
        )
    }

    /// Encodes both intervals. A rule that does not read while nobody looks has no `otherwise`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(whileWatched, forKey: .whileWatched)
        try container.encodeIfPresent(otherwise, forKey: .otherwise)
    }
}
