// SPDX-License-Identifier: Apache-2.0

import Foundation
import IOKit
import IOKit.storage
import SightCore

/// Reads the byte counters of every block storage driver in the I/O registry. Makes the system calls and nothing
/// else; `DiskIOReadings` turns what it returns into readings.
///
/// The keys are those of the public headers `IOKit/storage/IOBlockStorageDriver.h`,
/// `IOKit/storage/IOStorageProtocolCharacteristics.h`, `IOKit/storage/IOMedia.h` and `IOKit/IOBSD.h`. One read takes
/// a fraction of a millisecond (docs/engineering/vitals/disk.md), so it runs where it is called.
enum DriveReader {
    private static let log = SightLog(.vitals)

    /// How many times to walk the list of drives when it keeps changing during the walk.
    static let attempts = 3

    /// Every driver that has media, in the registry's order. A driver with no media (an empty card reader) has
    /// nothing to read or write and is left out. Every failure is passing: a later read can succeed.
    static func read() throws(SampleFailure) -> DriveSnapshot {
        var iterator: io_iterator_t = 0
        // IOServiceGetMatchingServices takes over the matching dictionary, so it is not released here.
        guard let matching = IOServiceMatching(kIOBlockStorageDriverClass),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else {
            throw .readFailed
        }
        defer { IOObjectRelease(iterator) }

        for _ in 0 ..< attempts {
            let drives = walk(iterator)
            if IOIteratorIsValid(iterator) != 0 {
                return DriveSnapshot(drives: drives)
            }
            // A drive came or went during the walk, so it may have missed or repeated one: walk again from the start.
            IOIteratorReset(iterator)
        }
        log.info("Disk activity: the list of drives kept changing during \(attempts, privacy: .public) walks")
        throw .readFailed
    }

    private static func walk(_ iterator: io_iterator_t) -> [DriveSnapshot.Drive] {
        var drives: [DriveSnapshot.Drive] = []
        while true {
            let driver = IOIteratorNext(iterator)
            guard driver != 0 else { return drives }
            defer { IOObjectRelease(driver) }
            if let drive = drive(at: driver) {
                drives.append(drive)
            }
        }
    }

    private static func drive(at driver: io_registry_entry_t) -> DriveSnapshot.Drive? {
        var registryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(driver, &registryID) == KERN_SUCCESS,
              let name = wholeMediaName(under: driver)
        else {
            return nil
        }
        let statistics = property(of: driver, kIOBlockStorageDriverStatisticsKey) as? [String: Any]
        let characteristics = protocolCharacteristics(above: driver)
        let interconnect = characteristics?[kIOPropertyPhysicalInterconnectTypeKey] as? String
        let location = characteristics?[kIOPropertyPhysicalInterconnectLocationKey] as? String
        return DriveSnapshot.Drive(
            name: name,
            registryID: registryID,
            location: location.flatMap(DriveLocation.init(registryValue:)).map { .known($0) } ?? .unknown(.notReported),
            isVirtual: interconnect.map { .known($0 == kIOPropertyPhysicalInterconnectTypeVirtual) }
                ?? .unknown(.notReported),
            bytesRead: counter(statistics?[kIOBlockStorageDriverStatisticsBytesReadKey]),
            bytesWritten: counter(statistics?[kIOBlockStorageDriverStatisticsBytesWrittenKey])
        )
    }

    /// The BSD name of the whole-disk media the driver presents, if it presents any and the name looks like one:
    /// a short run of letters and digits, such as `disk0`.
    private static func wholeMediaName(under driver: io_registry_entry_t) -> ObservedString? {
        var children: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(driver, kIOServicePlane, &children) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(children) }
        while true {
            let child = IOIteratorNext(children)
            guard child != 0 else { return nil }
            defer { IOObjectRelease(child) }
            guard IOObjectConformsTo(child, kIOMediaClass) != 0,
                  property(of: child, kIOMediaWholeKey) as? Bool == true,
                  let name = property(of: child, kIOBSDNameKey) as? String,
                  (1 ... 32).contains(name.utf8.count),
                  name.utf8.allSatisfy({ isASCIILetterOrDigit($0) })
            else {
                continue
            }
            return ObservedString(name)
        }
    }

    /// The "Protocol Characteristics" of the device the driver serves: how and where the drive is connected.
    private static func protocolCharacteristics(above driver: io_registry_entry_t) -> [String: Any]? {
        var device: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(driver, kIOServicePlane, &device) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(device) }
        return property(of: device, kIOPropertyProtocolCharacteristicsKey) as? [String: Any]
    }

    /// One property of a registry entry. Asking for the one key, not every property, keeps the read cheap.
    private static func property(of entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// A byte counter from the statistics dictionary, or `nil` when it is missing, not a number, or negative.
    private static func counter(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber else { return nil }
        let count = number.int64Value
        return count >= 0 ? UInt64(count) : nil
    }

    private static func isASCIILetterOrDigit(_ byte: UInt8) -> Bool {
        (0x30 ... 0x39).contains(byte) || (0x41 ... 0x5A).contains(byte) || (0x61 ... 0x7A).contains(byte)
    }
}
