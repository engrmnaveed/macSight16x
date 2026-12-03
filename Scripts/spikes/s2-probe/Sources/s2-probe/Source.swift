// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a reading measures.
enum Category: String, CaseIterable {
    case thermalLevel = "thermal level"
    case temperature
    case fan
    case power
    case voltage
    case current
    case gpu
}

/// One value read from one interface.
struct Reading {
    let category: Category
    /// Sensor or key name as the interface gives it (hardware names only; nothing personal).
    let name: String
    let value: Double
    let unit: String
}

/// How far Apple stands behind an interface.
enum Documentation: String {
    /// Function and meaning of the values are in Apple's headers or documentation.
    case documented = "documented"
    /// The call is documented (IORegistry property reads), the property names and units are not.
    case partly = "partly: documented call, undocumented keys"
    /// No header, no documentation. Symbols found in the SDK's stub files.
    case undocumented = "UNDOCUMENTED"
}

/// One way of reading sensors. Each source is opened once and then sampled on an interval.
protocol SensorSource: AnyObject {
    /// Short identifier used with `--source`.
    var id: String { get }
    /// The functions or registry classes it uses.
    var interface: String { get }
    var documentation: Documentation { get }
    /// What the person has to grant or do for it to work.
    var needs: String { get }
    /// Where the work happens, when it is not only in this process.
    var costNote: String { get }
    /// A system daemon that does part of the work for each read, if known.
    var servingDaemon: String? { get }
    /// Prepares the source. Returns nil when it is usable, or why it is not.
    func open() -> String?
    /// Reads every value once.
    func sample() -> [Reading]
}

extension SensorSource {
    var needs: String { "nothing" }
    var costNote: String { "" }
    var servingDaemon: String? { nil }
}

/// Every source, documented ones first.
func allSources() -> [SensorSource] {
    [
        ThermalStateSource(),
        ThermalPressureSource(),
        PMThermalSource(),
        PowerSourcesSource(),
        MetalSource(),
        BatteryRegistrySource(),
        GPURegistrySource(),
        GPUClientsSource(),
        HIDSensorSource(kind: .temperature),
        HIDSensorSource(kind: .temperature, namedOnly: true),
        HIDSensorSource(kind: .electrical),
        SMCSource(),
        SMCSource(fansOnly: true),
        IOReportSource(),
        IOReportSource(componentsOnly: true),
    ]
}
