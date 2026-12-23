// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// A run's totals beside its project (B6): "14 services, 2 new · sent 3.4 MB", "6 services · sent 1.1 MB", and the
    /// singulars ("1 service, 1 new"). `nil` when no figure is known. What is a service is
    /// `Destination.Naming.counted`; addresses with no name are counted beside them (`placesPart`).
    ///
    /// A figure is said as it is only when it is exact, zero included. One that is only a lower bound, where Sight saw
    /// part of what it counts, is said with "at least", each for itself: "At least 9 services · sent at least 640 KB"
    /// (the lead's ruling on the feed). One not known, or worked out from other facts, is left out, never shown as zero
    /// or as a guess, and the rest is still said ("14 services, 2 new", "Sent 3.4 MB"); so is a lower bound of zero,
    /// which says nothing. No new service leaves the count of new ones out, never ", 0 new", and a count of new ones is
    /// said only beside the count of services. A size above `Int64.max` bytes, which the formatter cannot take, is left
    /// out. Counts and sizes come only from the formatter.
    ///
    /// The figures of a session that began before today are of today's part of it, and the line says so before the
    /// first of them, so that none can be read as the whole session's: "Today: 9 services · sent 640 KB", "Today: sent
    /// 640 KB".
    static func serviceTotals(_ totals: ServiceTotals, context: SentenceContext) -> Sentence? {
        let leads = !totals.isTodaysPart
        let places = placesPart(totals, withNew: true, leading: leads, context.formatter)
        return totalsPart(places: places, sent: sentPart(totals, context.formatter), leading: leads)
            .map { Sentence(body: leads ? $0 : AgentsListKey.todaysPart.text($0)) }
    }

    /// The Apps row's title (B6): "Apps (12)", "Apps (at least 12)" (a proposal) where Sight saw only part of them, or
    /// "Apps" (a proposal) when how many apps were online today is not known.
    static func appsTitle(_ apps: AppsSummary?, context: SentenceContext) -> Sentence {
        guard let count = apps?.apps.said else { return Sentence(body: AgentRowKey.apps.text()) }
        let number = part(context.formatter.count(count.number), isWhole: count.isWhole, leading: false)
        return Sentence(body: AgentRowKey.appsCount.text(number))
    }

    /// The Apps row's line (B6): "5 online now · 9 services · sent 5.2 MB", each figure said as
    /// `serviceTotals(_:context:)` says them, and with no count of new services. `nil` when none is known. The figures
    /// are what the caller counted (`AppsSummary`): how a browser counts there is not decided here.
    static func appsTotals(_ apps: AppsSummary, context: SentenceContext) -> Sentence? {
        let formatter = context.formatter
        let online = apps.onlineNow.said.map { count in
            part(formatter.count(count.number), isWhole: count.isWhole, leading: true)
        }
        let leads = online == nil
        let rest = totalsPart(
            places: placesPart(apps.totals, withNew: false, leading: leads, formatter),
            sent: sentPart(apps.totals, formatter),
            leading: leads
        )
        guard let online else { return rest.map { Sentence(body: $0) } }
        guard let rest else { return Sentence(body: AgentRowKey.onlineNow.text(online)) }
        return Sentence(body: AgentRowKey.onlineNowAnd.text(online, rest))
    }

    /// The macOS row's title (B6): "macOS", the system's own name, with one span of the system's origin.
    static var macOSTitle: Sentence {
        Sentence(body: NameMarker.system(ActorPhraseKey.macOS.text(), slot: .actor))
    }

    /// The macOS row's line (B6): "12 services · sent 1.4 MB", as `serviceTotals(_:context:)` says them, with no count
    /// of new services, or "4 connections · sent 400 bytes" where one of its places is not kept. `nil` when none is
    /// known.
    static func macOSTotals(_ totals: ServiceTotals, context: SentenceContext) -> Sentence? {
        let places = placesPart(totals, withNew: false, leading: true, context.formatter)
        return totalsPart(places: places, sent: sentPart(totals, context.formatter), leading: true)
            .map { Sentence(body: $0) }
    }
}

/// The parts of a totals line, which an app's own line shares (`appDetail(_:context:)`). `leading` says whether the
/// part starts its line.
extension Sentence {
    /// Where something connected: its services, then the addresses with no name, counted apart since they may be of one
    /// service or of one already counted ("3 services and 2 addresses"; the lead's ruling on the feed's review). With
    /// addresses and no service, "2 addresses" alone: "0 services" would claim that none of them is one. Where a place
    /// is not kept, its connections instead ("4 connections"). `nil` when there is no count to say.
    static func placesPart(
        _ totals: ServiceTotals,
        withNew: Bool,
        leading: Bool,
        _ formatter: SightFormatter
    ) -> String? {
        if let connections = totals.connections {
            return connectionsPart(connections, leading: leading, formatter)
        }
        let addresses = totals.addresses.said.flatMap { $0.number > 0 ? $0 : nil }
        let services = totals.services.said.flatMap { addresses == nil || $0.number > 0 ? $0 : nil }
        let new = withNew ? totals.newServices.said.flatMap { $0.number > 0 ? $0 : nil } : nil
        let named = services.map { servicesPart($0, new: new, leading: leading, formatter) }
        let unnamed = addresses.map { addresses in
            let key = Plural.key(for: addresses.number, one: AgentRowKey.address, other: .addresses)
            return part(
                key.text(formatter.count(addresses.number)),
                isWhole: addresses.isWhole,
                leading: leading && services == nil
            )
        }
        return switch (named, unnamed) {
        case let (named?, unnamed?) where new != nil: AgentRowKey.newAndAddresses.text(named, unnamed)
        case let (named?, unnamed?): JoinPhrase.twoNames.text(named, unnamed)
        case let (one?, nil), let (nil, one?): one
        case (nil, nil): nil
        }
    }

    /// "14 services, 2 new", "1 service", "at least 9 services, at least 2 new". `new` is above zero, or `nil`.
    private static func servicesPart(
        _ services: (number: Int, isWhole: Bool),
        new: (number: Int, isWhole: Bool)?,
        leading: Bool,
        _ formatter: SightFormatter
    ) -> String {
        let count = formatter.count(services.number)
        let text = if let new {
            Plural.key(for: services.number, one: AgentRowKey.serviceNew, other: .servicesNew)
                .text(count, part(formatter.count(new.number), isWhole: new.isWhole, leading: false))
        } else {
            Plural.key(for: services.number, one: AgentRowKey.service, other: .services).text(count)
        }
        return part(text, isWhole: services.isWhole, leading: leading)
    }

    /// "8 connections", "1 connection", "at least 1 connection", or `nil` when there is no count to say.
    static func connectionsPart(_ connections: Figure<Int>, leading: Bool, _ formatter: SightFormatter) -> String? {
        connections.said.map { count in
            let number = formatter.count(count.number)
            let text = count.number == 1
                ? AgentsListKey.connection.text(number)
                : CountPhrase.connections.text(number)
            return part(text, isWhole: count.isWhole, leading: leading)
        }
    }

    /// The size sent, "at least 640 KB" for a lower bound, or `nil` when there is none to say (`Figure.said`) or it is
    /// too large for the formatter. "Sent" always comes before it, so it never leads.
    static func sentPart(_ totals: ServiceTotals, _ formatter: SightFormatter) -> String? {
        guard let sent = totals.sent.said, let bytes = Int64(exactly: sent.number) else { return nil }
        return part(formatter.byteSize(bytes), isWhole: sent.isWhole, leading: false)
    }

    /// Where something connected and the size sent as one part of a line: "6 services · sent 1.1 MB", "6 services", and
    /// the size alone, "Sent 1.1 MB" where it leads the line and "sent 1.1 MB" after another part. `nil` when neither
    /// is known.
    static func totalsPart(places: String?, sent: String?, leading: Bool) -> String? {
        switch (places, sent) {
        case let (places?, sent?): AgentRowKey.withSent.text(places, sent)
        case let (places?, nil): places
        case let (nil, sent?) where leading: AgentRowKey.sentAlone.text(sent)
        case let (nil, sent?): SummaryKey.sent.text(sent)
        case (nil, nil): nil
        }
    }

    /// A count or a size as it is, or after "at least" when it is not the whole ("At least" where it starts a line).
    static func part(_ text: String, isWhole: Bool, leading: Bool) -> String {
        guard !isWhole else { return text }
        return leading ? RowKey.atLeast.text(text) : ConnectionPhrase.atLeast.text(text)
    }
}

extension Figure where Value: BinaryInteger {
    /// The number a line can say, and whether it is the whole: an exact one, or a lower bound above zero. `nil` when
    /// there is none to say: not known, worked out from other facts, or "at least 0", which would read as a zero Sight
    /// does not know to be one.
    var said: (number: Value, isWhole: Bool)? {
        guard case let .known(number) = value else { return nil }
        return switch coverage {
        case .exact: (number, true)
        case .sampled: number > 0 ? (number, false) : nil
        case .inferred, .unavailable: nil
        }
    }
}
