// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// A run's totals beside its project (B6): "14 services, 2 new · sent 3.4 MB", "6 services · sent 1.1 MB", and the
    /// singulars ("1 service, 1 new"). `nil` when no figure is known.
    ///
    /// A figure is said only when it is known and its coverage is exact, as in the session's summary: one that is not
    /// known, a lower bound from sampling, or one worked out from other facts is left out, never shown as zero or as a
    /// guess, and the rest is still said ("14 services, 2 new", "Sent 3.4 MB"). No new service leaves the count of new
    /// ones out, never ", 0 new", and a count of new ones is said only beside the count of services. A size above
    /// `Int64.max` bytes, which the formatter cannot take, is left out. Counts and sizes come only from the formatter.
    static func serviceTotals(_ totals: ServiceTotals, context: SentenceContext) -> Sentence? {
        let services = servicesPart(totals, withNew: true, context.formatter)
        return totalsPart(services: services, sent: sentPart(totals, context.formatter), leading: true)
            .map { Sentence(body: $0) }
    }

    /// The Apps row's title (B6): "Apps (12)", or "Apps" (a proposal) when how many apps were online today is not known
    /// exactly, or when none of the person's was and the row holds only another account's program (`nil`).
    static func appsTitle(_ apps: AppsSummary?, context: SentenceContext) -> Sentence {
        guard let count = apps?.apps.exact else { return Sentence(body: AgentRowKey.apps.text()) }
        return Sentence(body: AgentRowKey.appsCount.text(context.formatter.count(count)))
    }

    /// The Apps row's line (B6): "5 online now · 9 services · sent 5.2 MB", each figure said only when known and
    /// exact, as `serviceTotals(_:context:)` says them, and with no count of new services. `nil` when none is known.
    /// The figures are what the caller counted (`AppsSummary`): how a browser counts there is not decided here.
    static func appsTotals(_ apps: AppsSummary, context: SentenceContext) -> Sentence? {
        let formatter = context.formatter
        let services = servicesPart(apps.totals, withNew: false, formatter)
        let sent = sentPart(apps.totals, formatter)
        guard let online = apps.onlineNow.exact.map(formatter.count) else {
            return totalsPart(services: services, sent: sent, leading: true).map { Sentence(body: $0) }
        }
        guard let rest = totalsPart(services: services, sent: sent, leading: false) else {
            return Sentence(body: AgentRowKey.onlineNow.text(online))
        }
        return Sentence(body: AgentRowKey.onlineNowAnd.text(online, rest))
    }

    /// The macOS row's title (B6): "macOS", the system's own name, with one span of the system's origin.
    static var macOSTitle: Sentence {
        Sentence(body: NameMarker.system(ActorPhraseKey.macOS.text(), slot: .actor))
    }

    /// The macOS row's line (B6): "12 services · sent 1.4 MB", as `serviceTotals(_:context:)` says them, with no count
    /// of new services. `nil` when none is known.
    static func macOSTotals(_ totals: ServiceTotals, context: SentenceContext) -> Sentence? {
        let services = servicesPart(totals, withNew: false, context.formatter)
        return totalsPart(services: services, sent: sentPart(totals, context.formatter), leading: true)
            .map { Sentence(body: $0) }
    }
}

/// The parts of a totals line, which an app's own line shares (`appDetail(_:context:)`).
extension Sentence {
    /// "14 services, 2 new", "1 service", or `nil` when the count is not known exactly. The count of new ones only
    /// with `withNew`, only when known exactly and above zero.
    static func servicesPart(_ totals: ServiceTotals, withNew: Bool, _ formatter: SightFormatter) -> String? {
        guard let services = totals.services.exact else { return nil }
        let count = formatter.count(services)
        if withNew, let new = totals.newServices.exact, new > 0 {
            return Plural.key(for: services, one: AgentRowKey.serviceNew, other: .servicesNew)
                .text(count, formatter.count(new))
        }
        return Plural.key(for: services, one: AgentRowKey.service, other: .services).text(count)
    }

    /// The size sent, or `nil` when it is not known exactly or too large for the formatter.
    static func sentPart(_ totals: ServiceTotals, _ formatter: SightFormatter) -> String? {
        totals.sent.exact.flatMap(Int64.init(exactly:)).map(formatter.byteSize)
    }

    /// The services and the size sent as one part of a line: "6 services · sent 1.1 MB", "6 services", and the size
    /// alone, "Sent 1.1 MB" where it leads the line and "sent 1.1 MB" after another part. `nil` when neither is known.
    static func totalsPart(services: String?, sent: String?, leading: Bool) -> String? {
        switch (services, sent) {
        case let (services?, sent?): AgentRowKey.withSent.text(services, sent)
        case let (services?, nil): services
        case let (nil, sent?) where leading: AgentRowKey.sentAlone.text(sent)
        case let (nil, sent?): SummaryKey.sent.text(sent)
        case (nil, nil): nil
        }
    }
}
