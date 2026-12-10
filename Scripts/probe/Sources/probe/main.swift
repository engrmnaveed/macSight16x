// SPDX-License-Identifier: Apache-2.0

import Foundation
import ProbeKit

let status = Command.run(
    arguments: Array(CommandLine.arguments.dropFirst()),
    source: LiveSystem(),
    output: { FileHandle.standardOutput.write(Data($0.utf8)) },
    errors: { FileHandle.standardError.write(Data($0.utf8)) }
)
exit(status)
