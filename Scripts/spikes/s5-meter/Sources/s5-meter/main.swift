// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Command-line arguments after the command name.
struct Arguments {
    let words: [String]

    func value(_ name: String) -> String? {
        guard let index = words.firstIndex(of: name), index + 1 < words.count else { return nil }
        return words[index + 1]
    }

    func flag(_ name: String) -> Bool {
        words.contains(name)
    }
}

let usage = """
usage:
  s5-meter render [--out DIR]
      PNGs of every A1 state at 1x and 2x over light, dark and tinted bars, and a contrast table.
  s5-meter live [--style template|colored|hybrid] [--interval 0|1|5] [--seconds N]
                [--state NAME|cycle] [--vary] [--fade] [--text] [--cache]
                [--skip-unchanged] [--label-every-redraw] [--proposed]
      Shows a real status item for N seconds (default 60, at most 110) after 3 s to settle,
      redrawing every --interval seconds (0 = never: the baseline), then quits and prints
      its own CPU time and energy from proc_pid_rusage.
      States: \(MeterState.allCases.map(\.rawValue).joined(separator: ", ")); cycle shows each for 8 s.
      --vary        change the fake levels on every redraw
      --fade        cross-fade each change over 200 ms in 6 frames
      --text        show value text as the button title
      --cache       reuse one image object per distinct drawing
      --skip-unchanged  do not touch the item when nothing changed
      --label-every-redraw  set the accessibility label on every redraw
      --proposed    draw the alternatives proposed in the S5 report
"""

let all = CommandLine.arguments.dropFirst()
let arguments = Arguments(words: Array(all.dropFirst()))

switch all.first {
case "render":
    do {
        try RenderCommand.run(arguments)
    } catch {
        FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
        exit(1)
    }
case "live":
    LiveCommand.run(arguments)
default:
    print(usage)
    exit(all.first == nil || all.first == "help" ? 0 : 2)
}
