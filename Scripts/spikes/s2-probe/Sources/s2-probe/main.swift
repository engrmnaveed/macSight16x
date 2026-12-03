// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// Spike S2 probe: which temperature, fan, power and GPU readings a program can get on a Mac
// as the logged-in user, with no root, no entitlement and nothing granted.
// Read-only. Sends nothing over the network.

let usage = """
usage: s2-probe <command> [options]

  machine   the tested Mac: model family, chip, macOS version, cores, battery
  list      every reading each interface gives, with the interface used
            [--summary] counts only   [--source id[,id]] limit to some sources
  cost      CPU time of reading each source every 1 s and every 5 s
            [--seconds 60]   [--source id[,id]]   [--interval s] one interval only
  table     Markdown table for docs/engineering/spikes/S2-sensors.md: list plus cost
            for every source  [--seconds 60]
  watch     headline readings side by side, to see which are live and whether they agree
            [--seconds 60] [--interval 5]

Sources, documented first:
  thermal-state, thermal-pressure, iopm-thermal, power-sources, metal,
  battery-registry, gpu-registry, gpu-clients    (documented call, undocumented keys)
  hid-temperature, hid-temperature-named, hid-electrical, smc, smc-fans,
  ioreport, ioreport-components                  (UNDOCUMENTED)

Nothing here needs sudo. Nothing is installed, changed, written or granted.
The SMC is only read; the probe has no way to write to it.
"""

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    print(usage)
    exit(64)
}
let options = Options(Array(arguments.dropFirst()))

// Line-buffered output, so that a long run shows progress when piped to a file.
setvbuf(stdout, nil, _IOLBF, 0)

// Calibrate the unit of proc_pid_rusage CPU times now. Calibration burns about 50 ms of CPU;
// done lazily, it would land inside the first measurement.
_ = RusageUnits.nanosecondsPerUnit

switch command {
case "machine": ListCommand.printMachine()
case "list": ListCommand.run(options)
case "cost": CostCommand.run(options)
case "table": TableCommand.run(options)
case "watch": WatchCommand.run(options)
default:
    print(usage)
    exit(64)
}
