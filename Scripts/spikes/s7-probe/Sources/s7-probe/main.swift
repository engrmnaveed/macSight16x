// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation

// Spike S7 probe: what can be observed on a Mac with no entitlement and no root.
// Read-only. Prints totals by default; `--detail` adds rows that are specific to the machine.

let usage = """
usage: s7-probe <command> [--detail] [options]

  connections    sockets per process through libproc, and for which processes
  listeners      listening sockets and their bind scope
  bytes          byte counts: documented sources, and the private statistics framework
  socket-list    is the kernel's system-wide socket list open to an unentitled program
  flows          real traffic: polling with libproc scored against the private framework
                 [--seconds 300]
  gaps           controlled load on a local listener: share of short connections missed
                 [--seconds 120] [--per-bucket 200]
  forkwatch      short-lived children of a known process: polling against kqueue fork events
                 [--count 50]
  cost           CPU time and wakeups of polling [--seconds 60] [--source libproc|statistics]
                 [--with-process-table]
  hostnames      sources of a name for a remote address [--reverse] [--limit 40]
  permissions    can the permission (TCC) databases be read as things stand
  startup        startup and background items readable without root
  attribution    signing identity, parent chain and responsible process
  audio          which processes use audio input, from CoreAudio
  userspace      does a system-stack TCP or QUIC connection appear as a socket
                 [--url https://www.apple.com/]  (makes HTTPS requests to that URL)

Nothing here needs sudo. Nothing is installed, changed or granted.
Only `hostnames --reverse` and `userspace` send anything to the network.
"""

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    print(usage)
    exit(64)
}
let options = Options(Array(arguments.dropFirst()))

// Unbuffered output, so that a long run shows progress when piped to a file.
setvbuf(stdout, nil, _IOLBF, 0)

switch command {
case "connections": ConnectionsCommand.run(options)
case "listeners": ConnectionsCommand.runListeners(options)
case "bytes": BytesCommand.run(options)
case "socket-list": SystemSocketListCommand.run(options)
case "flows": FlowsCommand.run(options)
case "gaps": GapsCommand.run(options)
case "cost": CostCommand.run(options)
case "hostnames": HostnamesCommand.run(options)
case "permissions": PermissionsCommand.run(options)
case "startup": StartupCommand.run(options)
case "attribution": AttributionCommand.run(options)
case "audio": AudioCommand.run(options)
case "userspace": UserSpaceCommand.run(options)
case "forkwatch": ForkWatchCommand.run(options)
default:
    print(usage)
    exit(64)
}
