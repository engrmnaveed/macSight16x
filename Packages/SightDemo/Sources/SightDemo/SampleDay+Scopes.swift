// SPDX-License-Identifier: Apache-2.0

import SightPolicy

/// One sample scope: whose it is, the preset it was made from and what Sight learned for it.
struct ScopeRow: Equatable {
    /// The session it is for, by the part its first process plays in `SampleDay.actorRows`. Where that session has a
    /// project the scope is for the project, and otherwise it is its actor's default scope.
    let session: SampleProcess

    /// The key the policy names the actor by where the bundled registry lists no such agent: the sample data's own,
    /// made up, and no real program's. `nil` for an agent the registry lists, which has its entry's key.
    var sampleKey: String?

    /// The preset it was made from.
    let preset: Preset

    /// What it does with something new, where the person set it otherwise than the preset does.
    var onNew: OnNew?

    /// The services Sight learned for it, which the preset's own list does not cover, each a plain entry of its own.
    let learned: [SampleService]

    /// The services its actor reached before the sample day and not on it.
    var earlier: [SampleService] = []

    /// How many bytes its session usually uploads to a new service, or `nil` where Sight has seen no such upload.
    var usualUpload: UInt64?
}

extension SampleDay {
    /// The scopes of the sample day, in the order the frames list their agents (B6, C4, C5). No app, no possible agent
    /// and not macOS has one.
    ///
    /// The registry gives no agent's model hosts yet, so a preset's "its model provider" covers nothing, and Anthropic
    /// is a learned entry. "The services it is connected to" covers nothing yet either, so OpenClaw's are learned.
    ///
    /// Codex's scope stops something new. That is why its connection to an unrecognized address was stopped the day
    /// before (B14's card); nothing it reached in the sample day is outside its scope.
    static let scopeRows: [ScopeRow] = [
        ScopeRow(
            session: .claudeCode, preset: .codingAgent, learned: [.anthropic, .acmeStaging] + samples(1, 2, 3, 4, 5, 6),
            usualUpload: 30000
        ),
        // In place of the scope the frames draw for Cursor, and the same but for whose it is. Claude Code reached all
        // it lists on the day itself, in one session or the other.
        ScopeRow(
            session: .claudeCodeInCursor, preset: .codingAgent, learned: [.anthropic] + samples(1, 2, 3, 4, 6)
        ),
        ScopeRow(
            session: .codex, preset: .codingAgent, onNew: .stop, learned: samples(1, 2, 3, 4, 6),
            earlier: [.npm, .pypi] + samples(4, 6)
        ),
        ScopeRow(
            session: .openClaw, sampleKey: "sample-openclaw", preset: .assistantBot,
            learned: [.gmail, .telegram] + samples(1, 2, 3, 4, 5, 6, 7)
        ),
    ]

    private static func samples(_ numbers: Int...) -> [SampleService] {
        numbers.map(SampleService.sample)
    }
}
