// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// What each of System's panels takes (B16). A panel the Mac has no source for is `nil` in `SystemOverview`: it is not
// drawn. A source that exists but cannot read says so in its metric's availability, and its panel stays. Each list of
// the apps that use the most is `nil` when there is no per-process provider at all (demo mode before M1-23): the list
// is left out; `.unknown(.notReported)` before its first pass; `.unknown(.notCovered)` where it cannot be read.

/// The CPU panel: usage with its history, the one-minute load average, and the apps that use the most CPU.
public struct SystemCPUPanel: Sendable, Codable, Hashable {
    /// Share of all cores' time in use (`cpu.usage`): the value, and a neutral line.
    public let usage: SystemMetricLine

    /// The load average over one minute (`cpu.load.1m`): the second line, "load 2.41".
    public let load: VitalMetric

    /// The top three apps by share of CPU, cores divided by the core count.
    public let users: Observed<SystemUserList>?

    /// Makes the panel.
    public init(usage: SystemMetricLine, load: VitalMetric, users: Observed<SystemUserList>?) {
        self.usage = usage
        self.load = load
        self.users = users
    }
}

/// The memory panel: the share in use with its history, the installed memory and the pressure, and the apps that use
/// the most memory.
public struct SystemMemoryPanel: Sendable, Codable, Hashable {
    /// The share of installed memory in use (`memory.used.share`): the value, and a neutral line.
    public let usage: SystemMetricLine

    /// The installed memory in bytes: "of 24 GB". Unknown leaves the clause out.
    public let installed: Observed<Int64>

    /// The pressure level, which the system reports only when it changes.
    public let pressure: MemoryPressureState

    /// The top three apps by memory in use.
    public let users: Observed<SystemUserList>?

    /// Makes the panel.
    public init(
        usage: SystemMetricLine,
        installed: Observed<Int64>,
        pressure: MemoryPressureState,
        users: Observed<SystemUserList>?
    ) {
        self.usage = usage
        self.installed = installed
        self.pressure = pressure
        self.users = users
    }
}

/// The network panel: the rates received and sent. It lists no apps: no documented source gives bytes per app
/// (spike S7 §4.2), so it says so in one sentence instead.
public struct SystemNetworkPanel: Sendable, Codable, Hashable {
    /// Bytes received per second (`network.received.rate`): the value, and the solid line.
    public let received: SystemMetricLine

    /// Bytes sent per second (`network.sent.rate`): the second value, and the dashed line.
    public let sent: SystemMetricLine

    /// Makes the panel.
    public init(received: SystemMetricLine, sent: SystemMetricLine) {
        self.received = received
        self.sent = sent
    }
}

/// The disk panel: the startup volume's free space and size, its read and write rates, and the apps that use the disk
/// most.
public struct SystemDiskPanel: Sendable, Codable, Hashable {
    /// The startup volume's free space in bytes (`disk.space.available`), as Finder shows it: the value.
    public let free: VitalMetric

    /// The startup volume's size in bytes (`disk.space.total`): "free of 994 GB", and the bar of used space.
    public let total: Observed<Int64>

    /// Bytes read per second (`disk.io.read.rate`): the solid line, with its key carrying the value.
    public let read: SystemMetricLine

    /// Bytes written per second (`disk.io.write.rate`): the dashed line, with its key carrying the value.
    public let write: SystemMetricLine

    /// The top three apps by bytes read plus bytes written.
    public let users: Observed<SystemUserList>?

    /// Makes the panel.
    public init(
        free: VitalMetric,
        total: Observed<Int64>,
        read: SystemMetricLine,
        write: SystemMetricLine,
        users: Observed<SystemUserList>?
    ) {
        self.free = free
        self.total = total
        self.read = read
        self.write = write
        self.users = users
    }
}

/// What the battery panel's second line says: the time left while discharging, the time to full while charging, or
/// nothing. Power draw is left out: it is for the battery's detail (docs/engineering/views.md §6.9).
public enum SystemBatteryLine: Sendable, Codable, Hashable {
    /// On battery: the time to empty in seconds (`battery.time.empty`), unknown while the system is estimating.
    case timeLeft(Observed<TimeInterval>)
    /// Charging: the time to full in seconds (`battery.time.full`), unknown while the system is estimating.
    case untilFull(Observed<TimeInterval>)
    /// Charged or on the adapter with nothing to say.
    case none
}

/// The battery panel: the charge with its history, the time left or to full, and the apps that use the most power.
public struct SystemBatteryPanel: Sendable, Codable, Hashable {
    /// The charge as a share of the full charge (`battery.charge`): the value, and a neutral line.
    public let charge: SystemMetricLine

    /// The second line: the time left or to full.
    public let timeLine: SystemBatteryLine

    /// The top three apps by processor power, in watts.
    public let users: Observed<SystemUserList>?

    /// Makes the panel.
    public init(charge: SystemMetricLine, timeLine: SystemBatteryLine, users: Observed<SystemUserList>?) {
        self.charge = charge
        self.timeLine = timeLine
        self.users = users
    }
}
