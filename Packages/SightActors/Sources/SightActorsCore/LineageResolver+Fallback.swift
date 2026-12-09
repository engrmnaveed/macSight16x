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
        let key = record.key
        let end = walk.end

        if let bundle = AppBundle.enclosing(record.executablePath) {
            return Attribution(process: key, actor: .app(bundlePath: bundle), link: .itself, walkEnd: end)
        }

        if let responsible {
            let link = AttributionLink.responsibleProcess(responsible.key)
            if let bundle = AppBundle.enclosing(responsible.record.executablePath) {
                return Attribution(process: key, actor: .app(bundlePath: bundle), link: link, walkEnd: end)
            }
            if case let .known(path) = responsible.record.executablePath {
                return Attribution(process: key, actor: .program(path: path), link: link, walkEnd: end)
            }
        }

        var depth = 1
        while depth < walk.count {
            if let ancestor = table.process(walk.keys[depth]),
               let bundle = AppBundle.enclosing(ancestor.executablePath)
            {
                return Attribution(
                    process: key,
                    actor: .app(bundlePath: bundle),
                    link: .ancestor(depth: depth),
                    walkEnd: end
                )
            }
            depth += 1
        }

        if end == .launchd, isPlatformChain(walk, in: table) {
            return Attribution(process: key, actor: .system, link: .itself, walkEnd: end)
        }

        switch record.executablePath {
        case let .known(path):
            return Attribution(process: key, actor: .program(path: path), link: .itself, walkEnd: end)
        case let .unknown(reason):
            return Attribution(process: key, actor: .notKnown(reason), link: .itself, walkEnd: end)
        }
    }

    /// Whether every process on the walk runs a program of macOS with a valid signature.
    private func isPlatformChain(_ walk: Walk, in table: some ProcessTable) -> Bool {
        var index = 0
        while index < walk.count {
            guard let record = table.process(walk.keys[index]),
                  case let .known(signing) = record.signing,
                  signing.isPlatformBinary,
                  signing.isValid
            else { return false }
            index += 1
        }
        return true
    }
}
