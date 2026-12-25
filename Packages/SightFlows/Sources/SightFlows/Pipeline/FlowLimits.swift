// SPDX-License-Identifier: Apache-2.0

public extension FlowPipeline {
    /// How long after a program started its signature may still come, by which it is known.
    ///
    /// Fifteen seconds is three looks of the sampling provider in the background. It finds a new process in one look,
    /// checks its signature after that look, and reports the signature with the next one, five seconds later; where
    /// many processes start at once some signatures come one look later still.
    static let signatureWait = Duration.seconds(15)
}

/// Every bound and every wait of the pipeline, in one place. The app uses the values here; a test may use smaller ones.
struct FlowLimits: Sendable, Hashable {
    /// How long a connection is held while it may still turn out a browser's. What is still open then is written with
    /// its far end not kept, for good.
    ///
    /// It is the wait for a signature. A shorter one would lose the far ends of programs that are no browser's; a
    /// longer one would put stored rows, and the place a crash's gap starts, further behind.
    var hold = FlowPipeline.signatureWait

    /// The most connections held at a time. Over it the oldest is written at once with what is known of it.
    ///
    /// It is the ticket's cap for the queue that waits for attribution (M2-07), which is this one: half of what one
    /// provider may have open, and with two places reserved for each in the write queue, half of that queue.
    var held = 4096

    /// The most changes that wait to be written, those being written included. When there is no room for more, the
    /// pipeline stops reading, and the provider's own way of falling behind takes over: a gap, then a resync. Only a
    /// revision that takes a far end back goes in over it: one at most for each connection that is open, remembered or
    /// being written.
    var queue = 16384

    /// The most changes written in one transaction. As many waiting are written at once.
    var batch = 2000

    /// The most far ends one transaction takes back. It ends with the last, and the next follows at once.
    ///
    /// For each the store looks through what it has of the process and works the place out again, so what one costs
    /// grows with what is stored of both. At the most the pipeline remembers of one program, a full batch of them would
    /// hold every other write for seconds (store.md §15.9).
    ///
    /// A session that is taken back ends a transaction by itself: where nothing names it, the store and SQLite look
    /// through three whole tables for what may.
    var clearings = 100

    /// How often what waits is written, and the providers are asked for their counts.
    var commitEvery = Duration.seconds(15)

    /// How long after the store could not clear where the browsers connected it is asked again, and the longest it may
    /// be. The wait doubles with each time in a row.
    ///
    /// Nothing is written meanwhile, so the first waits are short. A clearing can take minutes and gigabytes, and on a
    /// full disk it fails for as long as nobody makes room, so the later ones are not.
    var scrubAgain = Duration.seconds(60)
    var scrubAgainAtMost = Duration.seconds(3600)

    /// How long to wait after so many that failed in a row.
    func scrubWait(after failures: Int) -> Duration {
        guard failures > 0 else { return .zero }
        // Twenty doublings are more than any longest wait is worth, and are far from an overflow.
        return min(scrubAgain * (1 << min(failures - 1, 20)), scrubAgainAtMost)
    }

    /// How long after a connection is first reported its process is asked about. The two streams are not ordered
    /// against each other, and the session seam settles 250 ms after its own goes quiet.
    var firstAsk = Duration.milliseconds(400)

    /// How often a held connection's process is asked about again.
    var askAgain = Duration.seconds(1)

    /// How often the process of a stored connection with a provisional answer is asked about again: the sampling
    /// provider's interval in the background, since news comes with a look.
    var askForFinal = Duration.seconds(5)

    /// How often it is looked at whether the store knows this start's runs, while the app waits for that.
    var checkOpening = Duration.seconds(1)

    /// How long after a provider's stream ends it is subscribed to again.
    var resubscribeAfter = Duration.seconds(1)

    /// How long after Sight started its first look may come for the start to be an ordinary one: the sampling
    /// provider's interval in the background, which is how long Sight may go without a look at any time. A start that
    /// takes longer has a gap of its own, "not looking", after that of the time Sight was not running.
    var ordinaryStart = Duration.seconds(5)

    /// The most ended connections whose far end is held in memory because it is not stored.
    var recentFarEnds = 1024

    /// How long after a connection ended an answer that names a browser still takes back where it went, when it was
    /// handed over on a provisional one. While something of it waits to be written it is remembered for longer: this
    /// is looked at when a write is over and at each regular commit.
    ///
    /// A signature comes one to three looks after its program starts, so nearly every one is settled within fifteen
    /// seconds. Ten minutes leaves forty times that for a Mac that is busy or was asleep. After that an answer is no
    /// longer likely: the process is gone, and each one waited for is asked about every five seconds.
    var endedWait = Duration.seconds(600)

    /// The most ended connections remembered for that once they are written: as many as are held at a time, some 100
    /// bytes each. Those of which something waits come on top, and the write queue is their bound.
    var ended = 4096

    /// The most minutes of coverage that wait to be written, for each provider: a day of them. The oldest go first,
    /// and a minute with none reads as not observed.
    var coverageMinutes = 1440
}
