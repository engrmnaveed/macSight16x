// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import S3Shared

/// Spike S3's counting tool: it reads a capture from its standard input, as an ordinary user, and prints counts.
///
/// Exit status: 0 when a report was printed, 1 when it could not start or print, 2 for a usage error or when started
/// as root. What a run found, a missing truth file included, is in the report.
@main
enum TallyMain {
    static func main() {
        guard !Privilege.isRoot, let options = TallyOptions.parse(Array(CommandLine.arguments.dropFirst())) else {
            FileHandle.standardError.write(Data((TallyOptions.usage + "\n").utf8))
            exit(2)
        }
        guard !TruthFile.exists(at: options.truth), !(options.sample.map(TruthFile.exists) ?? false) else {
            FileHandle.standardError.write(Data("s3-tally: the truth file or the sample file exists already\n".utf8))
            exit(1)
        }
        // Control-C goes to every program of the pipeline. It is for the capture tool: that one ends, which ends the
        // stream, and the report is still made. The limits below end this one whatever happens.
        signal(SIGINT, SIG_IGN)
        // Reading ends at its own limit; this is the second bound, for the whole of the run.
        Watchdog.start(seconds: UInt32(options.seconds) + 30)
        var run = TallyRun(options)
        guard let json = ReportJSON.encode(run.run(reading: STDIN_FILENO)) else {
            exit(1)
        }
        FileHandle.standardOutput.write(json)
    }
}
