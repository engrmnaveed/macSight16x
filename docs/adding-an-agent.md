# Add or correct an agent

16x Sight recognizes a program by the pair of identifiers in its checked code signature. One pair can name only one entry. An agent starts a session that can include the tools it runs. An app, including an editor or a local model runtime, starts none.

You can [request an entry](https://github.com/engrmnaveed/macSight16x/issues/new?template=agent.yml) with the product name, a link to its maker and how you installed it. To propose the entry yourself, fork the project, clone your fork and create a branch from `main`. You need an Apple silicon Mac with macOS 26 or later and Xcode 27 or later. The [probe](../Scripts/probe/README.md) needs no developer account, administrator access or change to system settings.

## Read the signature on your Mac

1. Install the product as its maker directs. Start a normal task so its own programs are running. In Activity Monitor, search for the product and read its main program's PID. For a command in Terminal, choose the command itself and leave the shell alone.
2. In Terminal, from the repository root, build the probe and run it. Replace `PID` with the number you just found. If Xcode isn't selected, first run `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

   ```sh
   swift build --package-path Scripts/probe -c release
   PROBE="$(swift build --package-path Scripts/probe -c release --show-bin-path)/probe"
   "$PROBE" PID
   ```

3. The probe shows that process and its children. Use `"$PROBE" --ancestors PID` if you need to establish what launched it. Check a second product version the same way if available.
4. Find the block for the program that does the work. Require `valid, anchored to Apple` and **no** for platform binary, ad hoc signed and shell or interpreter. Stop at an unread or cut identifier, a missing team or an uncertain role. Report the gap in the issue.

## Make the entry

Copy an entry of the same kind in [agents.json](../Resources/Registry/agents.json). Keep the fields in order, indent by two spaces and sort entries by `key`. The [JSON Schema](../Resources/Registry/agents.schema.json) describes the fields. The [reader's rules](engineering/actors-and-agents.md#3-registry) also cover byte limits, Unicode, duplicate names and signatures, and excluded programs.

| Field | What to put there |
|---|---|
| `key`, `name`, `vendor` | A unique, stable key of lowercase letters, digits and hyphens (avoid the reserved `told-` prefix), the public product name and its maker. Keep the key on a correction. |
| `kind`, `surface`, `sessionRoot` | A command-line agent uses `agent`, `cli`, `true`. An unattended bot uses `bot`. An app uses `app` and `false`. Use `ide` only for an editor with an agent of its own. |
| `match` | One `codeSignature` rule per verified pair. Copy **team identifier** to `teamId` and **signing identifier** to `signingId` from the same block, preserving case. A file name, path or bundle name cannot supply either value. |
| `modelHosts` | Leave it `[]`. The probe observes no model hosts. |
| `defaultScope` | Use the narrowest suitable preset. Apps carry `model-only`, coding agents at most `coding-agent` and unattended bots at most `assistant-bot`. |

Exclude helpers, launchers, shells and interpreters, even ones signed by the maker. A rule for a signed interpreter would claim every script it ran. If an editor and its agent share a program, propose only the editor.

Raise `sequence` by one, set `updated` to the day of the change (`YYYY-MM-DD`) and leave `schema` at 1. Run `shasum -a 256 Resources/Registry/agents.json` and put the 64 hex digits in the `agents` entry of [CompiledDigests.swift](../Packages/SightActors/Sources/SightActorsSessions/CompiledDigests.swift) in the same commit. Keep the final newline.

Update the expected file, sequence, keys and session roots in [ShippedRegistryTests.swift](../Packages/SightActors/Tests/SightActorsSessionsTests/ShippedRegistryTests.swift). Record excluded pairs in [ShippedRegistryEntriesTests.swift](../Packages/SightActors/Tests/SightActorsSessionsTests/ShippedRegistryEntriesTests.swift). For an agent or bot, add its key's byte length plus two to the expected cost in both `RegistryTablePoolTests.swift` files (SightActors and SightPolicy). Update the [Verified with table](engineering/actors-and-agents.md#schema-1) and public descriptions.

Run `swift Scripts/check-digests.swift` and `swift test --package-path Packages/SightActors` for a first check. CI tests the schema against the registry reader and checks the bundled entries. Follow [the contribution steps](../CONTRIBUTING.md#proposing-a-change) for the full checks, sign-off and pull request. Leave signing the data file to the release process.

## Evidence and review

In the pull request, give the maker's link, installation method, product and macOS versions and a brief description of the task. Explain which process does the work and why each excluded program stays out. Say if you could check only one version. Paste the `probe output, format 1` line and only the product's own relevant blocks, including its helpers, for each version.

**Read the paste before posting.** The probe replaces your own home folder at the start of a path with `~` and shows tree indexes. Remove private paths, account and project names, and unrelated blocks. Keep home folders, process IDs, account names, arguments, environment values, tokens and configuration contents out of both the entry and the evidence. If an identifier contains personal information, leave it out and explain the gap.

A maintainer checks each point before accepting the entry.

- [ ] The evidence is safe to publish, repeatable and supports every pair exactly. Each pair identifies the intended program alone. No signing identifier belongs to an interpreter: the reader refuses only the names it knows, and one such as `com.example.python3.11` gets past it.
- [ ] The name and vendor read clearly. No payment, sponsorship or vendor request changes a label.
- [ ] The program's role supports its kind, surface, session behavior and scope. It cannot claim a browser or unrelated scripts.
- [ ] The sequence, date, digest, tests and documentation agree. CI passes. Missing evidence keeps an entry out.
