// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightVitals
import Synchronization
import Testing

/// The made-up counters stand in for `ReportLibrary`, so they cannot see what that file asks for by itself, or a source
/// that goes around it. The tests here read the code for both, and `PinnedCodeTests` compares the file whole.
///
/// No ordinary test lists a channel or subscribes to one. The measurement test does, when asked for.
struct ReportLibraryTests {
    static let file = DeviceRegistryTests.sources.appending(path: "ComponentPower/ReportLibrary.swift")

    /// The functions used. No header declares them.
    static let lookedUp = [
        "IOReportCopyChannelsInGroup", "IOReportCreateSubscription", "IOReportCreateSamples", "IOReportChannelGetGroup",
        "IOReportChannelGetChannelName", "IOReportChannelGetUnitLabel", "IOReportSimpleGetIntegerValue",
    ]

    /// Looks the names up in this Mac's library, which calls none of them.
    @Test func `seven functions are looked up, and one that is missing leaves none`() throws {
        let library = try #require(dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW))
        let asked = Mutex<[String]>([])
        let all = ReportFunctions { name in
            asked.withLock { $0.append(name) }
            return dlsym(library, name)
        }
        // A macOS release may take one away. Until then all seven are there.
        #expect(all != nil)
        #expect(asked.withLock { $0 } == Self.lookedUp)
        for missing in Self.lookedUp {
            let functions = ReportFunctions { $0 == missing ? nil : dlsym(library, $0) }
            #expect(functions == nil)
        }
    }

    @Test func `the file that makes the calls uses seven functions, and names no group and no channel`() throws {
        let code = try DeviceRegistryTests.code(of: Self.file)
        // Every text in it is the library, a function, or where the library keeps a list's channels.
        #expect(code.matches(of: /"([^"]*)"/).map { String($0.output.1) }
            == ["/usr/lib/libIOReport.dylib", "IOReportChannels"] + Self.lookedUp)
        // The only number in it is the zero that stands for no options.
        #expect(Set(DeviceRegistryTests.names(/\b(\d\w*)/, in: code)) == ["0"])
        #expect(DeviceRegistryTests.names(/\b(dlopen|dlsym)\b/, in: code) == ["dlopen", "dlsym"])
        // Each function is called in one place, with what the caller gave. A second call could ask for more.
        #expect(DeviceRegistryTests.names(/\bfunctions\??\.(\w+(?:\([^)]*\))?)/, in: code) == [
            "copyChannels(group as CFString, nil, 0, 0, 0)",
            "channels(in: listed)",
            "name(of: channel, in: group)",
            "createSubscription(nil, chosen, &answer, 0, nil)",
            "createSamples(subscription, channels, nil)",
            "channels(in: report)",
            "name(of: channel, in: group)",
            "channelUnit(channel)",
            "integerValue(channel, 0)",
        ])
    }

    /// A source that asks `ReportLibrary` itself goes around what a test gives it, and the test does not see what it
    /// asks for. So this Mac's counters are handed to the component power source, as they are, and to nothing else.
    @Test func `one source is handed the library as it is, and no code asks it for anything itself`() throws {
        let uses = try DeviceRegistryTests.lines { line in
            let code = line.replacing("ReportLibrary.Opener", with: "").replacing("ReportLibrary.Reader", with: "")
            return !DeviceRegistryTests.names(/\b(ReportLibrary|ReportFunctions)\b/, in: code).isEmpty
        }
        #expect(uses.filter { $0.key != "ReportLibrary.swift" } == [
            "ComponentPowerSource.swift": ["try ReportLibrary.subscribe(to: group, where: isWanted)"],
        ])
        // The group is named in one place, and what is wanted of it is said in one.
        let named = try DeviceRegistryTests.lines { line in
            line.contains("Energy Model") || !DeviceRegistryTests.names(/\b(subscribe\(P)/, in: line).isEmpty
        }
        #expect(named == [
            "PowerComponent.swift": [#"static let group = "Energy Model""#],
            "EnergySubscription.swift": [
                "read = try subscribe(PowerComponent.group) { PowerComponent(channelNamed: $0) != nil }",
            ],
        ])
    }

    @Test func `no other file names the library or its functions`() throws {
        let callers = try DeviceRegistryTests.lines { !DeviceRegistryTests.names(/(IOReport)/, in: $0).isEmpty }
        #expect(Set(callers.keys) == ["ReportLibrary.swift"])
    }
}
