// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Made-up folders for the project rule. The home folder is a made-up account's.
enum ProjectFixture {
    static let home = "/Users/example"

    static let rule: ProjectRule = {
        guard let rule = ProjectRule(home: home) else { preconditionFailure("The fixture home folder must be valid.") }
        return rule
    }()

    /// A working directory as a provider reports it.
    static func observed(_ path: String) -> Observed<ObservedString> {
        .known(ObservedString(path))
    }

    /// What the rule says of a path.
    static func finding(_ path: String) -> ProjectFinding {
        rule.finding(for: observed(path))
    }

    /// The folder of a path that is a project.
    static func folder(_ path: String) throws -> ProjectFolder {
        try #require(finding(path).folder, "Expected a project at a path the test gave.")
    }

    /// Every way a value can be turned into text on its way to a log or a screen dump.
    static func representations(of value: some Any) -> [String] {
        var dumped = ""
        dump(value, to: &dumped)
        return ["\(value)", String(describing: value), String(reflecting: value), dumped]
    }
}
