// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What the destination knowledge base would say about a sample service.
struct ServiceRow {
    /// `nil` for an address the knowledge base does not recognize.
    let name: String?
    let category: DemoDestination.Category
    let isNewToday: Bool
}

extension SampleDay {
    /// How many services the copy guide counts but does not name. The apps' 17 services need the most.
    static let sampleServiceCount = 16

    /// Every sample service, in a fixed order.
    static let services: [SampleService] = [
        .anthropic, .github, .npm, .pypi, .acmeStaging, .postgres, .telemetry, .notRecognized, .gmail, .telegram,
    ] + (1 ... sampleServiceCount).map(SampleService.sample)

    /// The copy guide's name and category for a service.
    static func row(for service: SampleService) -> ServiceRow {
        if case let .sample(number) = service {
            return ServiceRow(name: "Sample service \(number)", category: .unnamed, isNewToday: false)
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
    ]

    /// The host name and address of a sample service that the guide does not name.
    static func sampleHost(_ number: Int) -> (host: String, remote: Endpoint) {
        ("sample-\(number).example", Endpoint(address: .ipv4(192, 0, 2, UInt8(clamping: 10 + number)), port: 443))
    }
}
