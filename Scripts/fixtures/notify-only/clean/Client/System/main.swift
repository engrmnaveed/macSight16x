// SPDX-License-Identifier: Apache-2.0

import Dispatch

/// The system extension's entry point: start the clients' controller, then hand the main thread to Dispatch for good.
/// Compiled only by the spike's project, never by the package, so nothing on a development Mac makes a program of it.
let running = SpikeEntry.start()
withExtendedLifetime(running) {
    dispatchMain()
}
