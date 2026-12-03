// SPDX-License-Identifier: Apache-2.0

import Foundation

// The words both sides of the provider seam share (docs/engineering/architecture.md §16).
// They are here because SightNet and SightActors both use them and neither may import the other.

// MARK: - Coverage

/// How well a provider knows one kind of fact.
public enum Coverage: String, Sendable, Codable, Hashable, CaseIterable {
    /// The system reports it. One record can still lack it, and then says `UnknownReason.notReported`.
    case exact
    /// Seen only if it was there when the provider looked.
    case sampled
    /// Worked out from other facts. May be wrong.
    case inferred
    /// The provider cannot know it.
    case none
}

// MARK: - Observed

/// Why a record does not have a fact.
public enum UnknownReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// The provider cannot know this kind of fact. Its coverage of it is `Coverage.none`.
    case notCovered
    /// The provider knows this kind of fact but did not get it for this record.
    case notReported
}

/// A fact a provider may or may not have. Not knowing is a case of its own, never a zero, an empty
/// string or a default.
public enum Observed<Value> {
    /// The provider has the fact.
    case known(Value)
    /// The provider does not have the fact, and why.
    case unknown(UnknownReason)
}

public extension Observed {
    /// Whether the provider has the fact.
    var isKnown: Bool {
        switch self {
        case .known: true
        case .unknown: false
        }
    }

    /// Why the fact is missing, or `nil` if it is not missing.
    var unknownReason: UnknownReason? {
        switch self {
        case .known: nil
        case let .unknown(reason): reason
        }
    }

    /// Changes a known value and leaves an unknown one unknown, with its reason.
    func map<Result>(_ transform: (Value) throws -> Result) rethrows -> Observed<Result> {
        switch self {
        case let .known(value): try .known(transform(value))
        case let .unknown(reason): .unknown(reason)
        }
    }
}

extension Observed: Sendable where Value: Sendable {}
extension Observed: Equatable where Value: Equatable {}
extension Observed: Hashable where Value: Hashable {}

public extension Coverage {
    /// Whether a record's fact agrees with this coverage of it: a value only where there is coverage, and
    /// `notCovered` as the reason only where there is none.
    func allows(_ fact: Observed<some Any>) -> Bool {
        switch (self, fact) {
        case (.none, .unknown(.notCovered)): true
        case (.none, _): false
        case (_, .unknown(.notCovered)): false
        default: true
        }
    }
}

private enum ObservedCodingKeys: String, CodingKey {
    case known
    case unknown
}

extension Observed: Codable where Value: Codable {
    /// Decodes `{"known": value}` or `{"unknown": reason}`. Anything else is an error: nothing decodes to a
    /// default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: ObservedCodingKeys.self)
        switch (container.contains(.known), container.contains(.unknown)) {
        case (true, false):
            self = try .known(container.decode(Value.self, forKey: .known))
        case (false, true):
            self = try .unknown(container.decode(UnknownReason.self, forKey: .unknown))
        default:
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "A fact is coded under exactly one of the keys \"known\" and \"unknown\"."
                )
            )
        }
    }

    /// Encodes `{"known": value}` or `{"unknown": reason}`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: ObservedCodingKeys.self)
        switch self {
        case let .known(value): try container.encode(value, forKey: .known)
        case let .unknown(reason): try container.encode(reason, forKey: .unknown)
        }
    }
}

// MARK: - Observed text

/// Text read from another process, the network or a file: a host name, a process name, a path.
///
/// It is untrusted. Never build a command, a query, a path, a pattern or a prompt from it. Printing or
/// interpolating an `ObservedString` gives a fixed placeholder, never the text.
public struct ObservedString: Sendable, Hashable {
    /// The most text kept, in UTF-8 bytes. Longer text is cut and marked.
    public static let byteLimit = 4096

    /// The text as observed, cut to `byteLimit`. Untrusted.
    public let untrusted: String

    /// Whether the observed text was longer than `byteLimit` and was cut.
    public let isTruncated: Bool

    /// Wraps observed text, cutting it between characters if it is longer than `byteLimit`.
    public init(_ text: String) {
        self.init(text, alreadyTruncated: false)
    }

    private init(_ text: String, alreadyTruncated: Bool) {
        guard text.utf8.count > Self.byteLimit else {
            untrusted = text
            isTruncated = alreadyTruncated
            return
        }
        var kept = String.UnicodeScalarView()
        var size = 0
        for scalar in text.unicodeScalars {
            let width = UTF8.width(scalar)
            if size + width > Self.byteLimit {
                break
            }
            kept.append(scalar)
            size += width
        }
        untrusted = String(kept)
        isTruncated = true
    }
}

extension ObservedString: Codable {
    private enum CodingKeys: String, CodingKey {
        case text
        case truncated
    }

    /// Decodes the text, cutting it again if it is longer than `byteLimit`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let text = try container.decode(String.self, forKey: .text)
        let truncated = try container.decode(Bool.self, forKey: .truncated)
        self.init(text, alreadyTruncated: truncated)
    }

    /// Encodes the text and whether it was cut.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(untrusted, forKey: .text)
        try container.encode(isTruncated, forKey: .truncated)
    }
}

extension ObservedString: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The text is never printed.
    public var description: String {
        "<observed text>"
    }

    /// A fixed placeholder. The text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a record does not print the text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}

// MARK: - Process identity

/// Identifies one process: its pid and the moment it started. The system reuses pids; this pair is not reused.
public struct ProcessKey: Sendable, Hashable, Codable {
    /// The process identifier.
    public let pid: Int32

    /// When the process started, in whole microseconds since 1 January 1970 UTC, as the system reports it.
    ///
    /// A whole number and not a `Date`, so that two providers that see the same process make equal keys.
    public let startMicroseconds: Int64

    /// Makes a key from a pid and a start time in microseconds since 1 January 1970 UTC.
    public init(pid: Int32, startMicroseconds: Int64) {
        self.pid = pid
        self.startMicroseconds = startMicroseconds
    }

    /// Makes a key from a pid and the two parts of the start time the system reports. A time too large to
    /// hold is pinned to the largest value.
    public init(pid: Int32, startSeconds: Int64, microseconds: Int32) {
        let scaled = startSeconds.multipliedReportingOverflow(by: 1_000_000)
        let total = scaled.partialValue.addingReportingOverflow(Int64(microseconds))
        let pinned = startSeconds < 0 ? Int64.min : Int64.max
        self.init(pid: pid, startMicroseconds: scaled.overflow || total.overflow ? pinned : total.partialValue)
    }

    /// The start time as a date, for display.
    public var startDate: Date {
        Date(timeIntervalSince1970: Double(startMicroseconds) / 1_000_000)
    }
}

// MARK: - Gaps

/// Why a provider could not observe for a while.
public enum GapReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// The provider was not running.
    case notRunning
    /// The person turned it off.
    case switchedOff
    /// It could not keep up and dropped records.
    case fellBehind
    /// What it reads from stopped answering.
    case sourceFailed
}

/// A stretch of time in which a provider could not observe. Things may have been missed between the two times.
public struct ObservationGap: Sendable, Hashable {
    /// When the provider stopped observing.
    public let from: Date

    /// When it was observing again.
    public let to: Date

    /// Why it could not observe.
    public let reason: GapReason

    /// Makes a gap between two times. The earlier one becomes `from`, whichever way they are given.
    public init(from: Date, to: Date, reason: GapReason) {
        self.from = min(from, to)
        self.to = max(from, to)
        self.reason = reason
    }
}

extension ObservationGap: Codable {
    private enum CodingKeys: String, CodingKey {
        case from
        case to
        case reason
    }

    /// Decodes a gap and puts its two times in order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            from: container.decode(Date.self, forKey: .from),
            to: container.decode(Date.self, forKey: .to),
            reason: container.decode(GapReason.self, forKey: .reason)
        )
    }

    /// Encodes the two times and the reason.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(from, forKey: .from)
        try container.encode(to, forKey: .to)
        try container.encode(reason, forKey: .reason)
    }
}
