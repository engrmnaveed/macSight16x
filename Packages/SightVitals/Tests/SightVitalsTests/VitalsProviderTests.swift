// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Testing

/// Whoever is given a `VitalsProvider` reads, and says what is looked at. Nothing it can call through the protocol
/// changes or erases what was read (docs/engineering/architecture.md §6.4): erasing has one door,
/// `VitalsWiring.erase(_:)` in `SightPresentation`.
struct VitalsProviderTests {
    /// Every name the protocol's file gives its readers, in order, including the extension's defaults. The
    /// compiler says nothing when a requirement with a default is added. So a name is added here only for something
    /// that reads, and once `ReadingsOnly` in `SightPresentation` passes it on; else the app would get the default's
    /// answer, and not the sampler's.
    @Test func `a provider gives its readers these and nothing else`() throws {
        let code = try DeviceRegistryTests.code(of: DeviceRegistryTests.sources.appending(path: "VitalsProvider.swift"))
        #expect(DeviceRegistryTests.names(/\b(?:func|var|subscript|init)\s*(\w*)/, in: code) == [
            "capabilities", "latestSample", "metrics", "latest", "points", "points", "gaps", "chartPoints", "chartGaps",
            "facts", "updates", "setAttention",
            "chartPoints", "chartGaps", "capabilities",
        ])
    }

    /// In this package an extension of the protocol is in that file, where the test above reads it.
    @Test func `the protocol is extended in its own file alone`() throws {
        let extensions = try DeviceRegistryTests.lines { $0.contains(/\bextension\s+(?:\w+\.)?VitalsProvider\b/) }
        #expect(extensions == ["VitalsProvider.swift": ["public extension VitalsProvider {"]])
    }
}
