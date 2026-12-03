// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// UNDOCUMENTED INTERFACE. MEASUREMENT ONLY.
//
// libIOReport is a private library. The SDK ships its stub (usr/lib/libIOReport.tbd), which
// lists the function names, but no header, and Apple documents none of it. The argument lists
// below were confirmed here only by calling them. The channel groups read here ("Energy Model"
// and "GPU Stats") and their channel names were found by listing what this Mac offers. It is
// the same family of counters `powermetrics` reports, but read from an ordinary process with
// no root. Projects that describe reading it without root include the MIT-licensed macmon;
// this file was written for the spike without copying any project's source. Nothing here may
// go into the product unless the project owner agrees to adopt an undocumented interface.

private enum IOReportFunctions {
    typealias CopyAllChannels = @convention(c) (UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    typealias CopyChannelsInGroup =
        @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    typealias MergeChannels = @convention(c) (CFMutableDictionary, CFMutableDictionary, CFTypeRef?) -> Void
    typealias CreateSubscription = @convention(c) (
        UnsafeMutableRawPointer?, CFMutableDictionary,
        UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>, UInt64, CFTypeRef?
    ) -> OpaquePointer?
    typealias CreateSamples = @convention(c) (OpaquePointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    typealias CreateSamplesDelta = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    typealias ChannelString = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    typealias SimpleInteger = @convention(c) (CFDictionary, Int32) -> Int64
    typealias StateCount = @convention(c) (CFDictionary) -> Int32
    typealias StateName = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    typealias StateResidency = @convention(c) (CFDictionary, Int32) -> Int64

    struct Table {
        let copyAll: CopyAllChannels
        let copyGroup: CopyChannelsInGroup
        let merge: MergeChannels
        let subscribe: CreateSubscription
        let samples: CreateSamples
        let delta: CreateSamplesDelta
        let group: ChannelString
        let subgroup: ChannelString
        let name: ChannelString
        let unit: ChannelString
        let integer: SimpleInteger
        let stateCount: StateCount
        let stateName: StateName
        let residency: StateResidency
    }

    static func load() -> Table? {
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            guard let address = dlsym(handle, name) else { return nil }
            return unsafeBitCast(address, to: type)
        }
        guard let copyAll = symbol("IOReportCopyAllChannels", CopyAllChannels.self),
              let copyGroup = symbol("IOReportCopyChannelsInGroup", CopyChannelsInGroup.self),
              let merge = symbol("IOReportMergeChannels", MergeChannels.self),
              let subscribe = symbol("IOReportCreateSubscription", CreateSubscription.self),
              let samples = symbol("IOReportCreateSamples", CreateSamples.self),
              let delta = symbol("IOReportCreateSamplesDelta", CreateSamplesDelta.self),
              let group = symbol("IOReportChannelGetGroup", ChannelString.self),
              let subgroup = symbol("IOReportChannelGetSubGroup", ChannelString.self),
              let name = symbol("IOReportChannelGetChannelName", ChannelString.self),
              let unit = symbol("IOReportChannelGetUnitLabel", ChannelString.self),
              let integer = symbol("IOReportSimpleGetIntegerValue", SimpleInteger.self),
              let stateCount = symbol("IOReportStateGetCount", StateCount.self),
              let stateName = symbol("IOReportStateGetNameForIndex", StateName.self),
              let residency = symbol("IOReportStateGetResidency", StateResidency.self)
        else { return nil }
        return Table(
            copyAll: copyAll, copyGroup: copyGroup, merge: merge, subscribe: subscribe, samples: samples,
            delta: delta, group: group, subgroup: subgroup, name: name, unit: unit, integer: integer,
            stateCount: stateCount, stateName: stateName, residency: residency
        )
    }
}

/// Energy per component and GPU active residency, from IOReport deltas between samples.
/// With `componentsOnly`, the subscription keeps only whole-component energy channels (CPU, GPU,
/// Neural Engine, memory) and the GPU performance-state channel: the small set a product would read.
final class IOReportSource: SensorSource {
    let componentsOnly: Bool
    let documentation = Documentation.undocumented

    init(componentsOnly: Bool = false) {
        self.componentsOnly = componentsOnly
    }

    var id: String { componentsOnly ? "ioreport-components" : "ioreport" }

    var interface: String {
        componentsOnly
            ? "libIOReport: CPU Energy, GPU Energy, ANE, DRAM and GPUPH channels only"
            : "libIOReport: groups \"Energy Model\" and \"GPU Stats\", sampled as deltas"
    }

    /// Channel names kept with `componentsOnly`: exact names, or prefixes followed by a digit.
    private static let componentNames: Set = ["CPU Energy", "GPU Energy", "GPUPH"]
    private static let componentPrefixes = ["ANE", "DRAM"]

    private var functions: IOReportFunctions.Table?
    private var subscription: OpaquePointer?
    private var subscribed: CFMutableDictionary?
    private var previous: CFDictionary?
    private var previousTime = 0.0

    func open() -> String? {
        guard let table = IOReportFunctions.load() else { return "library or symbols not found" }
        functions = table
        guard let energy = table.copyGroup("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() else {
            return "no \"Energy Model\" channels"
        }
        if let gpu = table.copyGroup("GPU Stats" as CFString, "GPU Performance States" as CFString, 0, 0, 0)?
            .takeRetainedValue() {
            table.merge(energy, gpu, nil)
        }
        if componentsOnly {
            let dictionary = energy as NSMutableDictionary
            guard let channels = dictionary["IOReportChannels"] as? [NSDictionary] else { return "no channel list" }
            let kept = channels.filter { item in
                let name = table.name(item as CFDictionary)?.takeUnretainedValue() as String? ?? ""
                return Self.componentNames.contains(name) || Self.componentPrefixes.contains { prefix in
                    name.hasPrefix(prefix) && name.dropFirst(prefix.count).allSatisfy(\.isNumber)
                }
            }
            guard !kept.isEmpty else { return "none of the component channels exist" }
            dictionary["IOReportChannels"] = kept
        }
        var subscribedOut: Unmanaged<CFMutableDictionary>?
        guard let subscription = table.subscribe(nil, energy, &subscribedOut, 0, nil),
              let subscribed = subscribedOut?.takeRetainedValue() else { return "IOReportCreateSubscription failed" }
        self.subscription = subscription
        self.subscribed = subscribed
        previous = table.samples(subscription, subscribed, nil)?.takeRetainedValue()
        previousTime = monotonicSeconds()
        return previous == nil ? "IOReportCreateSamples failed" : nil
    }

    func sample() -> [Reading] {
        guard let functions, let subscription, let subscribed, let previous,
              let current = functions.samples(subscription, subscribed, nil)?.takeRetainedValue() else { return [] }
        let now = monotonicSeconds()
        let elapsed = now - previousTime
        self.previous = current
        previousTime = now
        guard elapsed > 0, let delta = functions.delta(previous, current, nil)?.takeRetainedValue() else { return [] }
        return readings(from: delta, elapsed: elapsed, functions: functions)
    }

    private func readings(from delta: CFDictionary, elapsed: Double, functions: IOReportFunctions.Table) -> [Reading] {
        guard let channels = (delta as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return [] }
        var readings: [Reading] = []
        for item in channels {
            let channel = item as CFDictionary
            let group = functions.group(channel)?.takeUnretainedValue() as String? ?? ""
            let name = sanitized(functions.name(channel)?.takeUnretainedValue() as String? ?? "")
            if group == "Energy Model" {
                let unit = functions.unit(channel)?.takeUnretainedValue() as String? ?? ""
                let scale: Double? = switch unit.trimmingCharacters(in: .whitespaces) {
                case "mJ": 1e-3
                case "uJ", "µJ": 1e-6
                case "nJ": 1e-9
                default: nil
                }
                guard let scale else { continue }
                let joules = Double(functions.integer(channel, 0)) * scale
                readings.append(Reading(category: .power, name: name, value: joules / elapsed, unit: "W"))
            } else if group == "GPU Stats" {
                let count = functions.stateCount(channel)
                guard count > 0 else { continue }
                var total = 0.0
                var active = 0.0
                for index in 0 ..< count {
                    let residency = Double(functions.residency(channel, index))
                    let state = functions.stateName(channel, index)?.takeUnretainedValue() as String? ?? ""
                    total += residency
                    if !["OFF", "IDLE", "DOWN"].contains(state.uppercased()) { active += residency }
                }
                if total > 0 {
                    readings.append(Reading(
                        category: .gpu, name: "\(name) active residency", value: 100 * active / total, unit: "%"
                    ))
                }
            }
        }
        return readings
    }

    /// Groups whose names are printed. Other group names are counted but never printed: some
    /// carry identifiers of the machine or of nearby devices (network peer addresses, UUIDs).
    static let groupsShown: Set = [
        "Energy Model", "GPU Stats", "CPU Stats", "SoC Stats", "AMC Stats", "PMP", "PMP0", "SMC", "Battery",
    ]

    struct Overview {
        var groups = 0
        var channels = 0
        /// Channels whose unit label looks like a temperature.
        var temperatureChannels = 0
        var shown: [(group: String, channels: Int, units: [String])] = []
    }

    /// What this Mac offers through IOReport: totals, and the sensor-related groups by name.
    func overview() -> Overview {
        var overview = Overview()
        guard let functions, let all = functions.copyAll(0, 0)?.takeRetainedValue(),
              let channels = (all as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return overview }
        var counts: [String: (Int, Set<String>)] = [:]
        for item in channels {
            let channel = item as CFDictionary
            let group = functions.group(channel)?.takeUnretainedValue() as String? ?? "?"
            let unit = (functions.unit(channel)?.takeUnretainedValue() as String? ?? "")
                .trimmingCharacters(in: .whitespaces)
            if ["C", "degC", "°C", "mC", "dC", "K"].contains(unit) { overview.temperatureChannels += 1 }
            var entry = counts[group] ?? (0, [])
            entry.0 += 1
            if !unit.isEmpty { entry.1.insert(sanitized(unit, limit: 12)) }
            counts[group] = entry
        }
        overview.groups = counts.count
        overview.channels = channels.count
        overview.shown = counts.filter { Self.groupsShown.contains($0.key) }
            .map { (group: $0.key, channels: $0.value.0, units: $0.value.1.sorted()) }
            .sorted { $0.group < $1.group }
        return overview
    }
}
