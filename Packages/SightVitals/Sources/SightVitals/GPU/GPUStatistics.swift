// SPDX-License-Identifier: Apache-2.0

/// What the GPU driver's entry in the I/O registry says, from the few keys the project reads and no other
/// (docs/decisions.md #42 A).
///
/// The registry calls are public and so is the class's name (`kIOAcceleratorClassName` in
/// `IOKit/graphics/IOAccelClientConnect.h`). The keys are not documented, so each can be missing or change its meaning
/// in any macOS release. A property is `nil` when the driver does not publish its key, or publishes it with another
/// type.
struct GPUStatistics: Sendable, Equatable {
    /// The generic class, which finds the driver's entry whatever name the chip's own class has. Spelled out here so
    /// that everything asked of the registry can be read in one place.
    private static let entryClass = "IOAccelerator"

    /// The keys read: the entry's one, and two inside its dictionary.
    private enum Key {
        static let statistics = "PerformanceStatistics"
        static let deviceUtilization = "Device Utilization %"
        static let memoryInUse = "In use system memory"
    }

    /// How busy the GPU is, in percent.
    let deviceUtilization: Int?
    /// The memory the GPU is using, in bytes.
    let memoryInUse: Int?

    /// Reads the two keys of the first GPU entry `find` gives, or returns `nil` when there is no entry or it publishes
    /// neither.
    static func read(from find: DeviceRegistry.Finder) -> GPUStatistics? {
        guard let values = find(entryClass)?.dictionary(Key.statistics) else { return nil }
        let statistics = GPUStatistics(
            deviceUtilization: values.integer(Key.deviceUtilization),
            memoryInUse: values.integer(Key.memoryInUse)
        )
        return statistics.deviceUtilization == nil && statistics.memoryInUse == nil ? nil : statistics
    }
}
