// SPDX-License-Identifier: Apache-2.0

/// One connection the lab is to make.
struct PlannedConnection: Sendable, Hashable {
    /// How it is made.
    enum Maker: Sendable, Hashable {
        /// By a program that has run for a while. Only a look can see it.
        case lasting
        /// By a `curl` that a shell starts for it, so many of them at once.
        case child(atOnce: Int)
        /// By a `curl` that a shell runs which its agent keeps for many of them (`LabPace`).
        case command
        /// As `lasting`, while the lab keeps the sampler from looking.
        case drill
    }

    let number: Int
    let owner: LabOwner
    let maker: Maker

    /// How long the server holds it, in milliseconds.
    let hold: Int
}

/// One order of the plan: the connections one owner makes at one time.
struct PlannedOrder: Sendable, Hashable {
    /// When, from the plan's beginning.
    let due: Duration
    let owner: LabOwner
    let maker: PlannedConnection.Maker
    let hold: Int
    /// The number of the first connection. A shell with several takes the numbers after it.
    let first: Int

    /// The connections it makes.
    var connections: [PlannedConnection] {
        let count = if case let .child(atOnce) = maker {
            atOnce
        } else {
            1
        }
        return (0 ..< count).map { PlannedConnection(number: first + $0, owner: owner, maker: maker, hold: hold) }
    }
}

/// What a check makes, at one rate of looks.
struct LabPlan: Sendable {
    /// The time between two looks.
    let interval: Duration

    /// How long the plan takes.
    let length: Duration

    /// The orders, the earliest first.
    let orders: [PlannedOrder]

    /// How much of everything a check makes.
    struct Size: Sendable {
        /// The holds of the lasting connections, in milliseconds.
        var lives: [Int]
        /// How many there are of each.
        var perLife: Int
        /// The holds of the connections that `curl` makes one at a time.
        var childHolds: [Int]
        /// How many there are of each, among the owners whose shells the fork watch looks at.
        var perChildHold: Int
        /// How many `curl`s one shell starts at once, once for each entry.
        var bursts: [Int]
    }

    /// Makes a plan of a length, which has to be a whole number of intervals.
    ///
    /// **When the lasting connections begin.** What a look misses of them depends on one thing: where between two looks
    /// they begin. Drawn at random, sixty of a kind would miss the rule by ten points now and then with nothing wrong.
    /// So they are spread evenly over that time, by steps of the golden ratio, and evenly over the plan.
    init(interval: Duration, length: Duration, size: Size) {
        self.interval = interval
        self.length = length
        var next = 1
        var orders: [PlannedOrder] = []
        func add(_ due: Duration, _ owner: LabOwner, _ maker: PlannedConnection.Maker, _ hold: Int) {
            let order = PlannedOrder(due: due, owner: owner, maker: maker, hold: hold, first: next)
            next += order.connections.count
            orders.append(order)
        }
        for (kind, hold) in size.lives.enumerated() {
            for (index, due) in Self.spread(size.perLife, over: length, interval, from: Double(kind) * 0.37)
                .enumerated()
            {
                add(due, LabOwner.lasting[(index + kind) % LabOwner.lasting.count], .lasting, hold)
            }
        }
        // One at a time: the kinds take turns, and each has the time of one step for itself.
        let children = size.childHolds.count * size.perChildHold
        for index in 0 ..< children {
            let owner = LabOwner.watched[(index / size.childHolds.count) % LabOwner.watched.count]
            add(length * index / children, owner, .child(atOnce: 1), size.childHolds[index % size.childHolds.count])
        }
        // A program in no session, and one whose agent has quit, start some too, which only a look can see.
        for (kind, hold) in size.childHolds.enumerated() {
            for (index, due) in Self.spread(size.perChildHold / 2, over: length, interval, from: Double(kind) * 0.29)
                .enumerated()
            {
                add(due, index % 2 == 0 ? .program : .outlived, .child(atOnce: 1), hold)
            }
        }
        for (index, atOnce) in size.bursts.enumerated() {
            let due = length * (2 * index + 1) / (2 * size.bursts.count)
            add(due, LabOwner.watched[index % LabOwner.watched.count], .child(atOnce: atOnce), 100)
        }
        // Long enough for a look to see each: what is not seen shows nothing of what is kept of it.
        for index in 0 ..< 10 {
            add(length * index / 10, .browser, .lasting, Int(LabLedger.alwaysSeen(at: interval) / .milliseconds(1)))
        }
        self.orders = orders.sorted { ($0.due, $0.first) < ($1.due, $1.first) }
    }

    /// So many moments, spread evenly over a length and over the time between two looks.
    static func spread(_ count: Int, over length: Duration, _ interval: Duration, from offset: Double) -> [Duration] {
        let intervals = Int(length / interval)
        return (0 ..< count).map { index in
            let phase = (offset + Double(index) * 0.618_033_988_749_895).truncatingRemainder(dividingBy: 1)
            return interval * (index * intervals / count) + interval * phase
        }
    }
}
