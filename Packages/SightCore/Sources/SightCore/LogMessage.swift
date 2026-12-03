// SPDX-License-Identifier: Apache-2.0

/// A message for `SightLog`, written as a string literal. Every interpolated value is private unless the call site
/// makes it public.
///
///     log.notice("Held a connection to \(host) after \(attempts, privacy: .public) attempts")
///
/// Here `host` is private and `attempts` is public. `privacy: .public` accepts only `PubliclyLoggable` types: the
/// compiler refuses it for `ObservedString`, `String` and `Substring`, because text may have been observed.
public struct LogMessage: Sendable, ExpressibleByStringInterpolation {
    /// Whether an interpolated value may appear in the clear. The only choice is `.public`: a value without
    /// `privacy:` is private.
    public enum Privacy: Sendable {
        /// Show the value in the clear.
        case `public`
    }

    /// One private value and the public text that follows it.
    struct Segment: Sendable, Equatable {
        var value: String
        var after: String
    }

    /// The public text before the first private value.
    let head: String

    /// Each private value in order, with the public text that follows it.
    let segments: [Segment]

    init(head: String, segments: [Segment]) {
        self.head = head
        self.segments = segments
    }

    /// Makes a message with no values.
    public init(stringLiteral value: String) {
        self.init(head: value, segments: [])
    }

    /// Makes a message from a literal with values in it.
    public init(stringInterpolation: StringInterpolation) {
        self.init(head: stringInterpolation.head, segments: stringInterpolation.segments)
    }

    /// The message as someone who may not see private data reads it in the log.
    var redacted: String {
        segments.reduce(head) { $0 + "<private>" + $1.after }
    }

    /// The same message with at most `limit` private values. The values past the last one allowed are joined into
    /// it, with the public text between them, so everything from there to the last value stays private.
    func folded(toAtMost limit: Int) -> LogMessage {
        let limit = max(limit, 1)
        guard segments.count > limit else { return self }
        let tail = segments.dropFirst(limit - 1)
        guard let last = tail.last else { return self }
        let joined = tail.dropLast().reduce("") { $0 + $1.value + $1.after } + last.value
        return LogMessage(
            head: head,
            segments: segments.prefix(limit - 1) + [Segment(value: joined, after: last.after)]
        )
    }

    /// Builds a message from a literal, keeping each value private unless the call site says `privacy: .public`.
    public struct StringInterpolation: StringInterpolationProtocol {
        var head = ""
        var segments: [Segment] = []

        /// Makes an empty message.
        public init(literalCapacity _: Int, interpolationCount: Int) {
            segments.reserveCapacity(interpolationCount)
        }

        /// Adds text from the literal. It is public.
        public mutating func appendLiteral(_ literal: String) {
            appendPublic(literal)
        }

        /// Adds a value as private.
        public mutating func appendInterpolation(_ value: some Any) {
            appendPrivate(String(describing: value))
        }

        /// Adds observed text as private. Where private data may be seen, the log shows the text, not a placeholder.
        public mutating func appendInterpolation(_ value: ObservedString) {
            appendPrivate(value.untrusted)
        }

        /// Adds a value in the clear. Only `PubliclyLoggable` types may be public.
        public mutating func appendInterpolation(_ value: some PubliclyLoggable, privacy _: Privacy) {
            appendPublic(String(describing: value))
        }

        /// Refuses to make observed text public.
        @available(*, unavailable, message: "Observed text is never public in the log. Leave out privacy:.")
        public mutating func appendInterpolation(_: ObservedString, privacy _: Privacy) {}

        /// Refuses to make a string public: it may hold observed text.
        @available(*, unavailable, message: "A string may hold observed text and is never public. Leave out privacy:.")
        public mutating func appendInterpolation(_: some StringProtocol, privacy _: Privacy) {}

        private mutating func appendPublic(_ text: String) {
            if segments.isEmpty {
                head += text
            } else {
                segments[segments.count - 1].after += text
            }
        }

        private mutating func appendPrivate(_ value: String) {
            segments.append(Segment(value: value, after: ""))
        }
    }
}
