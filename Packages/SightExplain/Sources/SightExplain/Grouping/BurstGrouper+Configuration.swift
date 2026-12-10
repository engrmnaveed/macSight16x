// SPDX-License-Identifier: Apache-2.0

public extension BurstGrouper {
    /// The numbers grouping turns on, given to the grouper as one value (the lead's ruling L4 on M2-10).
    ///
    /// Each is a starting value, to **Verify** against the recordings of real sessions (M2-17): they decide whether a
    /// timeline reads like the copy guide's sample day, and no real traffic has tested them yet.
    struct Configuration: Sendable, Equatable {
        /// Q. A connection joins a burst with nothing open only if it was placed no more than this after the burst's
        /// last activity, and such a burst stops taking connections once the stream has been read more than this past
        /// its last activity. **Verify**: 60 s.
        public let quiet: Duration

        /// M. A connection joins a flowing or stopped burst only if it was placed less than this after the burst's
        /// first sighting, and such a burst stops taking connections once the stream has been read this far past its
        /// first sighting. A held line has no span. **Verify**: 10 min.
        public let span: Duration

        /// The most bursts open at once for one subject and one class of line (flowing, held or stopped). One more
        /// seals the oldest of them that a limit may seal: any but a held line with an open connection. **Verify**: 64.
        public let openBurstsPerSubjectAndClass: Int

        /// The most bursts open at once in all. One more seals the oldest that a limit may seal of the subject with the
        /// most open bursts. **Verify**: 4,096.
        public let openBursts: Int

        /// The most tools a burst names. A connection through another tool is counted, not named. **Verify**: 4.
        public let tools: Int

        /// The most hosts a burst names. A connection to another host is counted, not named. **Verify**: 8.
        public let hosts: Int

        /// How long after an open connection's last sighting, past the provider's interval, a burst still reads as
        /// talking now. Not one of the six values of ruling L4: it is the plan's 2 s (part 2, "Open bursts").
        /// **Verify**: 2 s.
        public let talkingAllowance: Duration

        /// The starting values: Q = 60 s, M = 10 min, 64 open bursts for a subject and class, 4,096 in all, 4 tools,
        /// 8 hosts, and 2 s to read an open connection as talking. Each is to be verified.
        public static let standard = Configuration(
            quiet: .seconds(60),
            span: .seconds(600),
            openBurstsPerSubjectAndClass: 64,
            openBursts: 4096,
            tools: 4,
            hosts: 8,
            talkingAllowance: .seconds(2)
        )

        /// Makes a configuration. A count below 1 is taken as 1, and a time below zero as zero, so that every
        /// configuration groups.
        public init(
            quiet: Duration,
            span: Duration,
            openBurstsPerSubjectAndClass: Int,
            openBursts: Int,
            tools: Int,
            hosts: Int,
            talkingAllowance: Duration
        ) {
            self.quiet = max(quiet, .zero)
            self.span = max(span, .zero)
            self.openBurstsPerSubjectAndClass = max(openBurstsPerSubjectAndClass, 1)
            self.openBursts = max(openBursts, 1)
            self.tools = max(tools, 1)
            self.hosts = max(hosts, 1)
            self.talkingAllowance = max(talkingAllowance, .zero)
        }
    }
}
