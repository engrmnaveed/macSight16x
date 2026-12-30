// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What the destination knowledge base would say about a sample service.
struct ServiceRow {
    /// `nil` for an address the knowledge base does not recognize, and for what is not kept.
    let name: String?
    let category: DemoDestination.Category
    let isNewToday: Bool
}

extension SampleDay {
    /// The hosts of the services the copy guide counts but does not name, in order: the first is sample service 1.
    /// Each is under a name reserved for examples (RFC 2606), with labels that say what the thing is, and each has a
    /// registrable domain of its own, so no two are one destination. The demo's knowledge base lists none of them, so
    /// each reads as its host, as the guide's own `files.drop.example` does. Who reaches each (`traffic`): 1 to 3
    /// Claude Code in both its sessions, Codex, OpenClaw, Safari and macOS; 4 to 6 Claude Code, OpenClaw, Safari and
    /// macOS; 7 OpenClaw, Safari and macOS; 8 Safari and macOS; 9 and 10 Slack and macOS; 11 Mail and macOS; 12 Spotify
    /// and macOS; 13 Spotify; 14 to 16 Xcode. Safari is a browser, so only the connection stream says it reached 1 to
    /// 8: where it connected is not kept (`keepsDestinations(of:)`).
    static let sampleHosts = [
        "cdn.static-assets.example",
        "files.object-store.example",
        "certs.trust-check.example",
        "search.web-index.example",
        "images.media-host.example",
        "docs.reference-pages.example",
        "api.weather-feed.example",
        "video.stream-host.example",
        "api.team-chat.example",
        "files.chat-uploads.example",
        "imap.work-mail.example",
        "audio.music-cdn.example",
        "cache.audio-stream.example",
        "updates.devtools.example",
        "packages.code-index.example",
        "symbols.debug-store.example",
    ]

    /// How many services the sample day reaches that the copy guide does not name. The apps need the most: the 9 the
    /// guide counts for them, Gmail among them, and the 8 Safari reaches, which it does not count.
    static var sampleServiceCount: Int {
        sampleHosts.count
    }

    /// Every sample service, in a fixed order, and last the one destination that stands for what is not kept. A
    /// destination's identifier is made from its place here, so a new one goes at the end.
    static let services: [SampleService] = [
        .anthropic, .github, .npm, .pypi, .acmeStaging, .postgres, .telemetry, .notRecognized, .gmail, .telegram,
    ] + (1 ... sampleServiceCount).map(SampleService.sample) + [.notKept]

    /// The copy guide's name and category for a service.
    static func row(for service: SampleService) -> ServiceRow {
        if case let .sample(number) = service {
            return ServiceRow(name: sampleHost(number).host, category: .unnamed, isNewToday: false)
        }
        return namedServices[service] ?? ServiceRow(name: nil, category: .unrecognized, isNewToday: true)
    }

    /// The services the copy guide names. Toolchain telemetry and the unrecognized address are new today:
    /// the timeline and the hold say nothing on this Mac had reached them before.
    private static let namedServices: [SampleService: ServiceRow] = [
        .anthropic: ServiceRow(name: "Anthropic", category: .modelProvider, isNewToday: false),
        .github: ServiceRow(name: "GitHub", category: .codeHosting, isNewToday: false),
        .npm: ServiceRow(name: "npm", category: .packageRegistry, isNewToday: false),
        .pypi: ServiceRow(name: "PyPI", category: .packageRegistry, isNewToday: false),
        .acmeStaging: ServiceRow(name: "Acme staging", category: .yourOwnService, isNewToday: false),
        .postgres: ServiceRow(name: "Postgres on this Mac", category: .thisMacOnly, isNewToday: false),
        .telemetry: ServiceRow(name: "Toolchain telemetry", category: .analytics, isNewToday: true),
        .notRecognized: ServiceRow(name: nil, category: .unrecognized, isNewToday: true),
        .gmail: ServiceRow(name: "Gmail", category: .messaging, isNewToday: false),
        .telegram: ServiceRow(name: "Telegram", category: .messaging, isNewToday: false),
        .notKept: ServiceRow(name: nil, category: .notKept, isNewToday: false),
    ]

    /// The host name and address of a sample service that the guide does not name. A number past the table, which the
    /// tables never use, keeps the reserved form the hosts had before they were named.
    static func sampleHost(_ number: Int) -> (host: String, remote: Endpoint) {
        let host = sampleHosts.indices.contains(number - 1) ? sampleHosts[number - 1] : "sample-\(number).example"
        return (host, Endpoint(address: .ipv4(192, 0, 2, UInt8(clamping: 10 + number)), port: 443))
    }
}
