// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// For Scripts/check-notify-only: the entry may read the one kernel value and set its timer on their pinned lines, and
// nothing else of the kind. This file is never built: no target or package includes Scripts/fixtures.

import Darwin
import Dispatch

func start(_ timer: any DispatchSourceTimer, buffer: inout [CChar], size: inout Int) -> Bool {
    timer.schedule(deadline: .now(), repeating: .seconds(30), leeway: .seconds(1))
    timer.schedule(deadline: .now() + 1)  // expect: deadline=deadline
    guard sysctlbyname("kern.osproductversion", &buffer, &size, nil, 0) == 0 else {
        return false
    }
    return sysctlbyname("kern.procargs2", &buffer, &size, nil, 0) == 0  // expect: input=sysctlbyname
}
