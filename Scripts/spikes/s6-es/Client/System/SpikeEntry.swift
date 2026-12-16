// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
#if SWIFT_PACKAGE
    @testable import S6Client
    @testable import S6Shared
#endif

/// The running client: the controller and the timer that drives it, kept for as long as the extension runs.
final class SpikeRunning {
    let controller: SpikeController<EndpointSecuritySystem, ReportFileWriter>
    let timer: any DispatchSourceTimer

    init(controller: SpikeController<EndpointSecuritySystem, ReportFileWriter>, timer: any DispatchSourceTimer) {
        self.controller = controller
        self.timer = timer
    }
}

/// The extension's start: the real seam, the report's file, the system's clocks, and a timer on one serial queue that
/// calls the controller now and every 30 seconds. It takes no input: no argument, no environment value, no file and
/// no connection is read; the only values it starts from are the build's (`BuildValues`) and the macOS version.
enum SpikeEntry {
    static func start() -> SpikeRunning {
        let clock = SystemClock()
        let controller = SpikeController(
            system: EndpointSecuritySystem(),
            sink: ReportFileWriter(folder: ReportLocation.folder(clientIdentifier: BuildValues.clientIdentifier)),
            clock: clock,
            sampler: OwnUsage(),
            own: BuildValues.ownIdentity,
            osVersion: OSVersionText.parse(productVersion()),
            buildStamp: BuildValues.buildStamp
        )
        let queue = DispatchQueue(label: "s6.control", qos: .utility)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(30), leeway: .seconds(1))
        timer.setEventHandler {
            controller.tick(now: clock.continuousNanoseconds())
        }
        timer.activate()
        return SpikeRunning(controller: controller, timer: timer)
    }

    /// The text of the macOS version, `kern.osproductversion` (`sysctl(3)`): at most 31 bytes.
    private static func productVersion() -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 32)
        var size = buffer.count - 1
        guard sysctlbyname("kern.osproductversion", &buffer, &size, nil, 0) == 0 else {
            return []
        }
        return buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    }
}
