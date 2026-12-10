// SPDX-License-Identifier: Apache-2.0

/// The digests compiled into the app, one entry for each data file it bundles (architecture §11.1).
///
/// This is the one list: the app takes a bundled copy's digest from here, and `Scripts/check` reads this file
/// (`Scripts/check-digests.swift`) and fails when a file and its entry differ. Each entry is written as
/// `CompiledDigest(file: "…", sha256: "…")` with both values as plain text, so that the check can read it.
///
/// When a bundled file changes, run `shasum -a 256 <file>` from the repository's root and write the 64 hex digits it
/// prints as that entry's `sha256`, in the same commit as the file.
public enum CompiledDigests {
    /// The agent registry bundled with the app.
    public static let agents = CompiledDigest(
        file: "Resources/Registry/agents.json",
        sha256: "07136a4dc82d6e568f06ba8038f5b3691865f820132ba20b8111a9b6d2e9c34f"
    )

    /// Every entry.
    static let all = [agents]
}
