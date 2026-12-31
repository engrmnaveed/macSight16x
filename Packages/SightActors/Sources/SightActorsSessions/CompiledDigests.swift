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
        sha256: "c681726e71c33f6731e1ebc60d01fcd1f96203bd272de691d7baeb6462c0ca69"
    )

    /// Sight's own list of browsers.
    public static let browsers = CompiledDigest(
        file: "Resources/Registry/browsers.json",
        sha256: "7a6f6c13d8b11d4545a1ef89d1b9d0e964e0ef76db3b629cf1563ef68710cfaa"
    )

    /// Every entry.
    static let all = [agents, browsers]
}
