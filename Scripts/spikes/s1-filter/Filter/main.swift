// SPDX-License-Identifier: Apache-2.0

import Foundation
import NetworkExtension

// The system extension's entry point, as `NEProvider.startSystemExtensionMode()` documents it: start the provider
// machinery, then hand the main thread to Dispatch for good.
autoreleasepool {
    NEProvider.startSystemExtensionMode()
}

dispatchMain()
