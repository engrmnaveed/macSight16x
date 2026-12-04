// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// Makes the system calls the CPU source needs and returns plain values. Keeps no state.
///
/// Every interface here is documented: `host_processor_info` (`<mach/mach_host.h>`, `<mach/processor_info.h>`),
/// `getloadavg(3)`, and the `hw` and `kern` names of `sysctl(3)` and `<sys/sysctl.h>`. Each call takes microseconds,
/// so a read does not leave the cooperative pool.
enum CPUReader {
    /// The most performance levels believed. More is a value read wrong.
    static let levelLimit = 16

    /// Every core's counters and the load averages, or `nil` when the kernel did not return the counters.
    static func snapshot() -> CPUSnapshot? {
        guard let cores = coreTicks() else { return nil }
        return CPUSnapshot(cores: cores, loadAverages: loadAverages())
    }

    /// Each core's tick counters, in the order the kernel lists its processors, or `nil` when it did not return them.
    static func coreTicks() -> [CPUTicks]? {
        var processorCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &processorCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return nil }
        // The kernel copied the array into this process's memory, and it is ours to free once read.
        defer {
            let bytes = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(task, vm_address_t(UInt(bitPattern: info)), bytes)
        }
        // The array is `processorCount` `processor_cpu_load_info` structs, each `CPU_STATE_MAX` integers. Read it only
        // when its length says exactly that.
        let states = Int(CPU_STATE_MAX)
        let cores = Int(processorCount)
        guard cores > 0, Int(infoCount) == cores * states else { return nil }
        let integers = UnsafeBufferPointer(start: info, count: Int(infoCount))
        return (0 ..< cores).map { core in
            let base = core * states
            return CPUTicks(
                user: UInt32(bitPattern: integers[base + Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: integers[base + Int(CPU_STATE_SYSTEM)]),
                idle: UInt32(bitPattern: integers[base + Int(CPU_STATE_IDLE)]),
                nice: UInt32(bitPattern: integers[base + Int(CPU_STATE_NICE)])
            )
        }
    }

    /// The load averages over 1, 5 and 15 minutes.
    static func loadAverages() -> LoadAverages {
        withUnsafeTemporaryAllocation(of: Double.self, capacity: 3) { values in
            values.initialize(repeating: 0)
            // `getloadavg` fills up to three values and returns how many it filled, or -1.
            let returned = values.baseAddress.map { getloadavg($0, 3) } ?? -1
            func average(_ position: Int) -> Observed<Double> {
                let value = values[position]
                return returned > position && value.isFinite && value >= 0 ? .known(value) : .unknown(.notReported)
            }
            return LoadAverages(oneMinute: average(0), fiveMinutes: average(1), fifteenMinutes: average(2))
        }
    }

    /// The number of kinds of core (`hw.nperflevels`). `notCovered` where the system does not report it.
    static func levelCount() -> Observed<Int> {
        switch integer("hw.nperflevels") {
        case let .known(count) where (1 ... levelLimit).contains(count): .known(count)
        case .known: .unknown(.notReported)
        case let .unknown(reason): .unknown(reason)
        }
    }

    /// The facts about the processor, read now.
    static func facts() -> CPUFacts {
        CPUFacts(
            physicalCores: integer("hw.physicalcpu"),
            logicalCores: integer("hw.logicalcpu"),
            levels: levels(),
            bootTime: bootTime()
        )
    }

    /// Each kind of core and how many there are.
    static func levels() -> Observed<[CoreLevel]> {
        levelCount().map { count in
            (0 ..< count).map { level in
                CoreLevel(
                    index: level,
                    physicalCores: integer("hw.perflevel\(level).physicalcpu"),
                    logicalCores: integer("hw.perflevel\(level).logicalcpu")
                )
            }
        }
    }

    /// When the Mac last started (`kern.boottime`).
    static func bootTime() -> Observed<Date> {
        var name: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctl(&name, u_int(name.count), &time, &size, nil, 0) == 0,
              size == MemoryLayout<timeval>.size,
              time.tv_sec > 0
        else { return .unknown(.notReported) }
        return .known(Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1e6))
    }

    /// A 32-bit integer by `sysctl` name. `notCovered` when the system has no such name, `notReported` when the read
    /// failed. The name is one of ours, never observed text.
    static func integer(_ name: String) -> Observed<Int> {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return .unknown(errno == ENOENT ? .notCovered : .notReported)
        }
        guard size == MemoryLayout<Int32>.size, value >= 0 else { return .unknown(.notReported) }
        return .known(Int(value))
    }

    /// This process's send right to the host port, taken once: each call of `mach_host_self()` adds a reference.
    private static let host = mach_host_self()

    /// This process's own task port, for freeing what the kernel copied in.
    private static var task: mach_port_t {
        mach_task_self_
    }
}
