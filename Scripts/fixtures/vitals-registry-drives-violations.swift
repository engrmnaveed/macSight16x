// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for the SightVitals registry rule in Scripts/check-imports.swift (`RegistryCheck`), read as the
// reader of drives (Disk/DriveReader.swift), which walks the block storage drivers and reads documented keys. The check
// fails unless it refuses exactly the lines marked `expect` below. This file is never built: no target or package
// includes Scripts/. Unmarked lines must pass: the calls that walk the drivers and read one key at a time.

import Foundation
import IOKit
import IOKit.storage

func walk() {
    var iterator: io_iterator_t = 0
    IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOBlockStorageDriverClass), &iterator)
    let driver = IOIteratorNext(iterator)
    _ = IOIteratorIsValid(iterator)
    IOIteratorReset(iterator)
    _ = IOObjectConformsTo(driver, kIOMediaClass)
    var identifier: UInt64 = 0
    IORegistryEntryGetRegistryEntryID(driver, &identifier)
    var children: io_iterator_t = 0
    IORegistryEntryGetChildIterator(driver, kIOServicePlane, &children)
    var device: io_registry_entry_t = 0
    IORegistryEntryGetParentEntry(driver, kIOServicePlane, &device)
    _ = IORegistryEntryCreateCFProperty(driver, kIOBSDNameKey as CFString, kCFAllocatorDefault, 0)
    IOObjectRelease(driver)
}

func beyond(_ driver: io_registry_entry_t) {
    var properties: Unmanaged<CFMutableDictionary>?
    IORegistryEntryCreateCFProperties(driver, &properties, kCFAllocatorDefault, 0) // expect: refused
    _ = IORegistryEntrySearchCFProperty(driver, kIOServicePlane, kIOBSDNameKey as CFString, nil, 0) // expect: refused
    IORegistryEntrySetCFProperty(driver, "Example" as CFString, 1 as CFNumber) // expect: refused
    var connection: io_connect_t = 0
    IOServiceOpen(driver, mach_task_self_, 0, &connection) // expect: refused
    // The one-entry search is DeviceRegistry.swift's: this reader names the class of the drivers and no other.
    _ = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("ExampleClass")) // expect: refused
}
