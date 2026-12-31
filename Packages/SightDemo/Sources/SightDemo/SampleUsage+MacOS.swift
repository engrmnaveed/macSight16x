// SPDX-License-Identifier: Apache-2.0

/// The frames' "macOS" row has 212 processes, 3% of the Mac's CPU, 2.1 GB and 0.7 W.
/// Twelve of the person's own services have figures of their own, and the rest, 200 of them,
/// share what the row's totals leave, equally.
extension SampleUsage {
    /// The twelve with figures of their own: pid, name, path, then
    /// [share of the Mac's CPU, memory in bytes, bytes read a second, bytes written a second, watts].
    private static let named: [SampleUse] = [
        SampleUse(101, "sharingd", "/usr/libexec/sharingd", [0.0040, 150_000_000, 30000, 40000, 0.06]),
        SampleUse(102, "rapportd", "/usr/libexec/rapportd", [0.0032, 90_000_000, 10000, 10000, 0.05]),
        SampleUse(103, "bird", "/usr/libexec/bird", [0.0021, 70_000_000, 5000, 10000, 0.03]),
        SampleUse(104, "cloudd", "/usr/libexec/cloudd", [0.0018, 110_000_000, 5000, 10000, 0.03]),
        SampleUse(105, "akd", "/usr/libexec/akd", [0.0010, 140_000_000, 20000, 100_000, 0.02]),
        SampleUse(106, "callservicesd", "/usr/libexec/callservicesd", [0.0006, 12_000_000, 0, 5000, 0.01]),
        SampleUse(107, "routined", "/usr/libexec/routined", [0.0004, 6_000_000, 0, 0, 0.01]),
        SampleUse(108, "usernoted", "/usr/libexec/usernoted", [0.0003, 20_000_000, 0, 5000, 0.01]),
        SampleUse(109, "lsd", "/System/Library/CoreServices/lsd", [0.0005, 15_000_000, 0, 0, 0.01]),
        SampleUse(110, "trustd", "/usr/libexec/trustd", [0.0004, 30_000_000, 0, 5000, 0.01]),
        SampleUse(111, "nsurlsessiond", "/usr/libexec/nsurlsessiond", [0.0003, 25_000_000, 0, 5000, 0.01]),
        SampleUse(112, "secd", "/usr/libexec/secd", [0.0002, 18_000_000, 0, 0, 0.01]),
    ]

    /// The names the other processes of the row take in turn.
    private static let serviceNames = [
        "xpcproxy", "mdworker_shared", "UserEventAgent", "pboard", "sharingd", "rapportd", "bird", "cloudd",
        "photolibraryd", "akd", "callservicesd", "routined", "assistantd", "suggestd", "knowledge-agent",
        "CommCenter", "chronod", "WindowManager", "universalaccessd", "ScreenTimeAgent",
    ]

    static let macOS: SampleApp = {
        let rest = 212 - named.count
        let share = parts(0.030 - named.reduce(0) { $0 + $1.share }, rest)
        let memory = wholeParts(2.1 * SampleVitals.gibibyte - named.reduce(0) { $0 + $1.memory }, rest)
        let read = wholeParts(100_000 - named.reduce(0) { $0 + $1.read }, rest)
        let write = wholeParts(300_000 - named.reduce(0) { $0 + $1.write }, rest)
        let power = parts(0.70 - named.reduce(0) { $0 + $1.power }, rest)
        let generated = (0 ..< rest).map { index in
            let name = serviceNames[index % serviceNames.count]
            return SampleUse(
                Int32(113 + index),
                name,
                "/usr/libexec/\(name)",
                [share[index], memory[index], read[index], write[index], power[index]]
            )
        }
        return SampleApp(processes: named + generated)
    }()
}
