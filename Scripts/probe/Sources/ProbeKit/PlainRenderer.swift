// SPDX-License-Identifier: Apache-2.0

/// Writes a report as text a person can read and paste. Every piece of observed text goes through
/// `Escaping.plain`; the words around it are fixed.
public enum PlainRenderer {
    /// The version of the layout, printed on the first line.
    public static let format = 1

    private static let labelWidth = 22

    /// The report as text, ending in a line break.
    public static func render(_ report: Report) -> String {
        var lines = header(report)
        for process in report.processes {
            lines.append("")
            lines.append(contentsOf: block(process))
        }
        if !report.isComplete {
            lines.append("")
            lines.append(
                "Not every process is listed: a limit was reached (\(Limits.processes) processes in a report, "
                    + "\(Limits.linksAbove) links above a process)."
            )
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func header(_ report: Report) -> [String] {
        let count = report.processes.count
        return [
            "probe output, format \(format)",
            "requirement checked: \(AppleAnchorCheck.requirementText)",
            "Home folder shown as ~. Paths are cut at \(Limits.pathCharacters) characters and identifiers at "
                + "\(Limits.identifierCharacters), and a cut is marked.",
            "Read: executable path and code signature. Not read: arguments, environment, working directory.",
            "\(count) \(count == 1 ? "process" : "processes") listed.",
        ]
    }

    private static func block(_ process: ProcessReport) -> [String] {
        let parent = process.parentIndex.map { "parent [\($0)]" } ?? "parent not listed"
        var lines = ["[\(process.index)] \(roleWords(process.role)), \(parent)"]
        lines.append(row("path", pathValue(process.path)))
        lines.append(contentsOf: signingRows(process.signing))
        lines.append(row("shell or interpreter", shellValue(process.isShellOrInterpreter)))
        if let failure = process.descendantsNotRead {
            lines.append(row("descendants", "not read (\(failure.text))"))
        }
        return lines
    }

    private static func roleWords(_ role: ProcessRole) -> String {
        switch role {
        case .pointedAt: "pointed at"
        case .descendant: "descendant"
        case .ancestor: "ancestor"
        }
    }

    private static func row(_ label: String, _ value: String) -> String {
        let padding = String(repeating: " ", count: max(1, labelWidth - label.count - 1))
        return "    \(label):\(padding)\(value)"
    }

    private static func pathValue(_ path: Observation<Shown>) -> String {
        switch path {
        case let .read(shown): text(shown)
        case let .notRead(failure): notRead(failure)
        }
    }

    private static func signingRows(_ signing: Observation<SigningReport>) -> [String] {
        let anchorLabel = AppleAnchorCheck.requirementText
        switch signing {
        case let .read(report):
            return [
                row("signing identifier", optionalText(report.identifier)),
                row("team identifier", optionalText(report.teamIdentifier)),
                row("platform binary", yesNo(report.isPlatformBinary)),
                row("ad hoc signed", yesNo(report.isAdHoc)),
                row(anchorLabel, anchorValue(report.appleAnchor)),
            ]
        case let .notRead(failure):
            let value = notRead(failure)
            return [
                row("signing identifier", value),
                row("team identifier", value),
                row("platform binary", value),
                row("ad hoc signed", value),
                row(anchorLabel, value),
            ]
        }
    }

    /// Escaped text, with a mark after it when it was cut.
    private static func text(_ shown: Shown) -> String {
        let escaped = shown.text.isEmpty ? "(empty)" : Escaping.plain(shown.text)
        return shown.isCut ? "\(escaped) [cut at \(shown.limit) characters]" : escaped
    }

    private static func optionalText(_ shown: Shown?) -> String {
        shown.map(text) ?? "none"
    }

    private static func notRead(_ failure: ReadFailure) -> String {
        "not read (\(failure.text))"
    }

    private static func yesNo(_ value: Bool) -> String {
        value ? "yes" : "no"
    }

    private static func shellValue(_ value: Bool?) -> String {
        value.map(yesNo) ?? "unknown (path not read)"
    }

    private static func anchorValue(_ check: AppleAnchorCheck) -> String {
        switch check {
        case .validAndAnchored:
            return "valid, anchored to Apple"
        case .validNotAnchored:
            return "valid, not anchored to Apple"
        case let .invalid(status):
            return "invalid (status \(status))"
        case let .couldNotBeChecked(status):
            guard let status else {
                return "could not be checked"
            }
            return "could not be checked (status \(status))"
        }
    }
}
