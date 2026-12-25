// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import SightPolicy

/// Which form a burst's sentence takes, decided from its facts alone, before any word is chosen: what is said is
/// decided here, and how it is said at each depth in `Sentence.connection(_:at:depth:context:)`.
///
/// No form states more than the burst knows (hard rule 12): an amount appears only when it is known, never as a zero
/// when it is not, and says "at least" where a gap may have left it short (`Burst.countsAreLeast`).
enum ConnectionForm: Equatable {
    /// A flowing line: let through, or no filter decided.
    case flowing(Flowing)
    /// A held line, worded by its hold's outcome.
    case held(Held)
    /// A stopped line, and the reason it was stopped for.
    case stopped(reason: ReasonCode?)

    /// What a flowing line says, the first that applies:
    ///
    /// 1. **New** (copy guide §3): Sight had not seen the subject contact the destination before. It wins over the
    ///    rest, as the guide's 09:26 row has no amount though the connection sent 8 KB (design-outcome §10).
    /// 2. **Talking**, while a connection is open and seen within its provider's interval of the watermark; **last
    ///    seen**, with when (`WhenPhrase`), while one is open but has not been seen lately (architecture §16.8). An
    ///    open connection's bytes are not known yet.
    /// 3. **An amount**, once every connection ended with known counts (`Burst.bytes`): downloaded, from a package
    ///    registry that sent back more than `downloadRatio` times what it was sent; otherwise the larger direction, and
    ///    both when the smaller is at least one `smallerDirectionShare`th of the larger (plan part 3); nothing, when
    ///    both are zero. Where a gap may have left the counts short, each amount says "at least" and there is no form
    ///    for nothing; 1× leaves such an amount out (`ConnectionWording`), as it does a hold's.
    /// 4. **Talked**, with no amount: a count Sight lacks is never worded as none.
    ///
    /// Which words say it, those that tell who opened the connections or neutral ones, is the wording's to choose by
    /// the burst's direction (`ConnectionWording.isNeutral`).
    enum Flowing: Equatable {
        case new
        case talking
        case lastSeen(String)
        case downloaded(String)
        case sent(String)
        case received(String)
        case sentAndReceived(sent: String, received: String)
        case nothing
        case talked
    }

    /// What a held line says: how much was tried, how the hold stands, and whether nothing was sent at all.
    struct Held: Equatable {
        let amount: Amount
        let outcome: Outcome
        /// Whether the line's connections sent nothing at all, before the hold or after (`Burst.bytes`, which counts
        /// what a connection sent before it was held), with no gap inside the line or in the life of a connection in
        /// it: "Nothing was sent." (B10) only then.
        let nothingSent: Bool
    }

    /// How much a hold's connections tried to send.
    enum Amount: Equatable {
        /// Known for each connection the grouper followed, with no gap inside the line.
        case exact(String)
        /// Known, but a gap fell inside the line, so connections joined to the hold may not have been seen: never a
        /// complete count (the lead's ruling W2 c). 1× leaves it out; 4× and 16× say "at least".
        case atLeast(String)
        /// Not known, or the grouper could not follow every connection (`Burst.untracked`), which may count one twice;
        /// also zero as far as is known with a gap inside the line, since "at least 0 bytes" says nothing.
        case unknown
    }

    /// How a hold stands, as its line says it.
    enum Outcome: Equatable {
        case waiting
        case keptStopped
        case stoppedAtTimeout
        case allowedOnce
        case allowedForSession
        case addedToScope
        /// The line closed while its hold still read as waiting: the grouper has no input for a hold's outcome yet
        /// (M3), so nothing is said of one, and never "Waiting for you.".
        case notKnown
    }

    /// A registry's download: it sent back more than this many times what it was sent. **Verify** against M2-17's
    /// recordings (the lead's ruling R11 on M2-10).
    static let downloadRatio: UInt128 = 10

    /// Both directions are named when the smaller is at least one this-many-th of the larger, and otherwise only the
    /// larger. **Verify** against M2-17's recordings (ruling R11).
    static let smallerDirectionShare: UInt128 = 10

    /// The form of a burst's sentence, or `nil` for a flowing or stopped burst with no connection left: every one moved
    /// to the burst of another key, and the line it left says nothing. An emptied held line still has its hold's
    /// outcome, and is worded with no amount.
    init?(_ burst: Burst, at watermark: Watermark, formatter: SightFormatter) {
        switch burst.line {
        case .flowing:
            guard burst.connections > 0 else { return nil }
            self = .flowing(Self.flowing(burst, at: watermark, formatter: formatter))
        case let .held(hold):
            self = .held(Self.held(burst, hold, formatter: formatter))
        case let .stopped(reason):
            guard burst.connections > 0 else { return nil }
            self = .stopped(reason: reason)
        }
    }

    /// A size as a sentence shows it, or `nil` when the formatter cannot show it: a sum past what it takes reads as
    /// no amount, never as the placeholder.
    static func size(_ bytes: UInt64, _ formatter: SightFormatter) -> String? {
        guard let value = Int64(exactly: bytes) else { return nil }
        let text = formatter.byteSize(value)
        return text == SightFormatter.placeholder ? nil : text
    }

    private static func flowing(_ burst: Burst, at watermark: Watermark, formatter: SightFormatter) -> Flowing {
        if burst.firstContact.forActor == .known(true) {
            return .new
        }
        if burst.openConnections > 0 {
            if burst.isTalking(at: watermark) {
                return .talking
            }
            // Never the last activity: that can be a look that found another of its connections gone.
            let when = WhenPhrase.moment(burst.lastKnownOpen, now: watermark.now, formatter: formatter)
            return when.map { .lastSeen($0) } ?? .talked
        }
        guard case let .known(bytes) = burst.bytes,
              let sent = size(bytes.sent, formatter),
              let received = size(bytes.received, formatter)
        else { return .talked }
        let fromRegistry = burst.destination.isPackageRegistry
        guard burst.countsAreLeast else {
            return amount(bytes, sent: sent, received: received, fromRegistry: fromRegistry) ?? .nothing
        }
        let atLeast = ConnectionPhrase.atLeast
        return amount(
            bytes,
            sent: atLeast.text(sent),
            received: atLeast.text(received),
            fromRegistry: fromRegistry
        ) ?? .talked
    }

    /// Which amounts a flowing line names, or `nil` when both are zero.
    private static func amount(_ bytes: ByteCounts, sent: String, received: String, fromRegistry: Bool) -> Flowing? {
        let (out, back) = (UInt128(bytes.sent), UInt128(bytes.received))
        if out == 0, back == 0 {
            return nil
        }
        if fromRegistry, out * downloadRatio < back {
            return .downloaded(received)
        }
        if back > out, out * smallerDirectionShare < back {
            return .received(received)
        }
        if out > back, back * smallerDirectionShare < out {
            return .sent(sent)
        }
        return .sentAndReceived(sent: sent, received: received)
    }

    /// What a held line says. The 4× row's Sent cell reads it too, so that the cell and the sentence follow one rule.
    static func held(_ burst: Burst, _ hold: Burst.Hold, formatter: SightFormatter) -> Held {
        var amount = Amount.unknown
        // "At least 0 bytes" says nothing and reads as zero, so it is no amount.
        if case let .known(bytes) = hold.attempted, burst.untracked == 0, burst.connections > 0,
           bytes > 0 || !hold.gapInside, let text = size(bytes, formatter)
        {
            amount = hold.gapInside ? .atLeast(text) : .exact(text)
        }
        let outcome: Outcome = switch hold.outcome {
        case .waiting: burst.isClosed ? .notKnown : .waiting
        case .keptStoppedByYou: .keptStopped
        case .stoppedAtTimeout: .stoppedAtTimeout
        case .allowedOnce: .allowedOnce
        case .allowedForSession: .allowedForSession
        case .addedToScope: .addedToScope
        }
        // Where the counts may be short, a zero is only the least that was sent.
        let nothingSent = if case let .known(bytes) = burst.bytes, !burst.countsAreLeast {
            bytes.sent == 0
        } else {
            false
        }
        return Held(amount: amount, outcome: outcome, nothingSent: nothingSent)
    }
}

extension Burst {
    /// Whether the line's counts may be less than what its connections carried, so that no word states one exactly, a
    /// zero included. A count is exact only where it is the system's own total for each connection, and no record says
    /// that of a connection a gap started in the life of (`acrossGap`); with a gap inside a held line, connections
    /// joined to the hold may also not have been seen (`Hold.gapInside`). Every place that words an amount asks this,
    /// so that a row and the inspector follow one rule.
    var countsAreLeast: Bool {
        if case let .held(hold) = line, hold.gapInside {
            return true
        }
        return acrossGap > 0
    }
}

extension Destination {
    /// Whether the destination is a recognized service the knowledge base files under package registries, which the
    /// guide's burst pattern names as "{Registry}" (copy guide §3, Burst).
    var isPackageRegistry: Bool {
        isRecognizedService && category == .packageRegistries
    }
}
