// SPDX-License-Identifier: Apache-2.0

/// Where each measured signal of policy-engine §4 starts.
public enum SignalLimits {
    /// An upload of more bytes than this counts for any destination: "over 10 MB", counted as the interface shows it.
    public static let uploadBytes: UInt64 = 10_000_000

    /// An upload to a new destination counts when it is more than this many times the actor's usual.
    public static let timesUsualUpload: UInt64 = 5

    /// This many devices on the local network within a minute, or more, are "many". Provisional until the replay of
    /// recorded sessions sets it (M3-05).
    public static let localDevices = 10

    /// Nobody is at the Mac once it has been idle for longer than this.
    public static let idleTime = Duration.seconds(600)

    /// A sensitive read counts up to this long before the connection, that moment included. No signal reads it until
    /// M5.
    public static let sensitiveReadWindow = Duration.seconds(120)
}
