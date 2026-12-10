// SPDX-License-Identifier: Apache-2.0

import SightCore

extension LineageResolver {
    /// The answer for a process in no session, in this order: its own app bundle, the process responsible
    /// for it, the nearest app on its chain, macOS, its program, or not known.
    func fallback(
        for record: ObservedProcess,
        walk: Walk,
        responsible: ResponsibleProcess?,
        in table: some ProcessTable
    ) -> Attribution {
        func answer(_ actor: AttributedActor, _ link: AttributionLink) -> Attribution {
            Attribution(
                process: record.key,
                actor: actor,
                enclosing: nil,
                link: link,
                walkEnd: walk.end,
                responsibility: Responsibility(of: record)
            )
        }

        if let bundle = AppBundle.enclosing(record.executablePath) {
            return answer(.app(bundlePath: bundle), .itself)
        }

        if let responsible {
            let link = AttributionLink.responsibleProcess(responsible.key)
            if let bundle = AppBundle.enclosing(responsible.record.executablePath) {
                return answer(.app(bundlePath: bundle), link)
            }
            if case let .known(path) = responsible.record.executablePath {
                return answer(.program(path: path), link)
            }
        }

        var depth = 1
        while depth < walk.count {
            if let ancestor = table.record(walk.keys[depth]),
               let bundle = AppBundle.enclosing(ancestor.executablePath)
            {
                return answer(.app(bundlePath: bundle), .ancestor(depth: depth))
            }
            depth += 1
        }

        if walk.end == .launchd, isPlatformChain(walk, in: table) {
            return answer(.system, .itself)
        }

        switch record.executablePath {
        case let .known(path):
            return answer(.program(path: path), .itself)
        case let .unknown(reason):
            return answer(.notKnown(reason), .itself)
        }
    }

    /// Whether every process on the walk runs a program of macOS with a signature anchored to Apple.
    private func isPlatformChain(_ walk: Walk, in table: some ProcessTable) -> Bool {
        var index = 0
        while index < walk.count {
            guard let record = table.record(walk.keys[index]),
                  case let .known(signing) = record.signing,
                  signing.isPlatformBinary,
                  signing.validity == .anchoredToApple
            else { return false }
            index += 1
        }
        return true
    }
}
