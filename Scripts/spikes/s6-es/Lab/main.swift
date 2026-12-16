// SPDX-License-Identifier: Apache-2.0

import Darwin

/// Spike S6's lab tool: a background helper app run from Terminal by the path of its executable inside the host,
/// `.../Contents/Helpers/S6 Lab.app/Contents/MacOS/s6-lab <scenario>`, on the test Mac only.
exit(LabMain.run(Array(CommandLine.arguments.dropFirst())))
