// SPDX-License-Identifier: Apache-2.0

/// Writes a report as one JSON document. Text keeps the cuts the report made, which the `cut` list of each
/// process names, and is escaped so that it reads back as the cut text and no control or direction
/// character is printed raw.
public enum JSONRenderer {
    /// The version of the document's layout, in its `format` key.
    public static let format = 1

    /// The report as one JSON document, ending in a line break.
    public static func render(_ report: Report) -> String {
        document(report).rendered() + "\n"
    }

    static func document(_ report: Report) -> JSONValue {
        .object([
            .init("format", .integer(format)),
            .init("requirement", .string(AppleAnchorCheck.requirementText)),
            .init("limits", .object([
                .init("pathCharacters", .integer(Limits.pathCharacters)),
                .init("identifierCharacters", .integer(Limits.identifierCharacters)),
                .init("processes", .integer(Limits.processes)),
                .init("linksAbove", .integer(Limits.linksAbove)),
            ])),
            .init("ancestorsRequested", .bool(report.includesAncestors)),
            .init("complete", .bool(report.isComplete)),
            .init("processes", .array(report.processes.map(process))),
        ])
    }

    private static func process(_ process: ProcessReport) -> JSONValue {
        let signing = process.signing.value
        var members: [JSONValue.Member] = [
            .init("index", .integer(process.index)),
            .init("parentIndex", process.parentIndex.map(JSONValue.integer) ?? .null),
            .init("role", .string(process.role.rawValue)),
            .init("path", text(process.path.value)),
            .init("signingIdentifier", text(signing?.identifier)),
            .init("teamIdentifier", text(signing?.teamIdentifier)),
            .init("platformBinary", flag(signing?.isPlatformBinary)),
            .init("adHocSigned", flag(signing?.isAdHoc)),
            .init("appleAnchor", .string(anchorName(signing?.appleAnchor))),
            .init("appleAnchorStatus", status(signing?.appleAnchor)),
            .init("shellOrInterpreter", flag(process.isShellOrInterpreter)),
            .init("cut", .array(cutFields(process).map(JSONValue.string))),
        ]
        members.append(.init("notRead", notRead(process)))
        return .object(members)
    }

    private static func text(_ shown: Shown?) -> JSONValue {
        shown.map { .string($0.text) } ?? .null
    }

    private static func flag(_ value: Bool?) -> JSONValue {
        value.map(JSONValue.bool) ?? .null
    }

    /// The names of the fields whose text was cut.
    private static func cutFields(_ process: ProcessReport) -> [String] {
        var names: [String] = []
        if process.path.value?.isCut == true {
            names.append("path")
        }
        if process.signing.value?.identifier?.isCut == true {
            names.append("signingIdentifier")
        }
        if process.signing.value?.teamIdentifier?.isCut == true {
            names.append("teamIdentifier")
        }
        return names
    }

    /// The fields that could not be read, each with the reason. Empty when everything was read.
    private static func notRead(_ process: ProcessReport) -> JSONValue {
        var members: [JSONValue.Member] = []
        if let failure = process.path.failure {
            members.append(.init("path", .string(failure.text)))
        }
        if let failure = process.signing.failure {
            members.append(.init("signature", .string(failure.text)))
        }
        if let failure = process.descendantsNotRead {
            members.append(.init("descendants", .string(failure.text)))
        }
        return .object(members)
    }

    /// `notRead` stands for a signature that was not read, which the process's `notRead` object explains.
    private static func anchorName(_ check: AppleAnchorCheck?) -> String {
        switch check {
        case .validAndAnchored: "validAndAnchored"
        case .validNotAnchored: "validNotAnchored"
        case .invalid: "invalid"
        case .couldNotBeChecked: "couldNotBeChecked"
        case nil: "notRead"
        }
    }

    private static func status(_ check: AppleAnchorCheck?) -> JSONValue {
        switch check {
        case let .invalid(status): .integer(Int(status))
        case let .couldNotBeChecked(status?): .integer(Int(status))
        default: .null
        }
    }
}
