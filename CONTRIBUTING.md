# Contributing to 16x Sight

Thank you for looking. 16x Sight is an open-source macOS menu bar app that shows what software does on a Mac after access is granted. This guide covers how to propose a change and the rules every contribution follows.

## Where the project stands

The first version, 1.0, is being built, and there has been no release. The repository holds the plan and the design (the vision, the requirements, the architecture and the approved screens) and the code built so far. The app shows the menu bar meter, Glance (the panel that opens from it) with its dropdowns, and the main window's System section, with vitals read from the Mac or, with `--demo`, from built-in sample data. In demo mode the window also has the Now, Activity, Agents and Network pages of a sample day. The app does not show the connections of your own Mac yet. What each version is planned to hold is in [the roadmap](docs/planning/roadmap.md).

## What you can do today

- **Tell us what is wrong or unclear in the plan.** Start with [the vision](docs/product/VISION.md), then [the requirements](docs/product/PRD.md) and [the architecture](docs/engineering/architecture.md). An issue that points at a confusing sentence, a gap, or a claim that goes too far is useful.
- **Check platform facts.** Statements marked **Verify** in the docs are hypotheses about how macOS behaves. If you know the answer, open an issue with a source or an observation someone else can repeat.
- **Tell us which agents and services Sight should recognize.** Use the "Add or correct an agent" and "Add or correct a service" issue forms. The tool that collects agent fingerprints exists (`Scripts/probe`), and the bundled list holds its first eight entries, read on real installs. The way to contribute to the data files is planned (M2-19), so for now a request records what is needed and where it is documented.
- **Review the design.** The screens and their notes are in [docs/design/](docs/design/). Interface wording follows [the copy guide](docs/design/copy-guide.md).
- **Build the app** by following [the build guide](docs/building-from-source.md), and open an issue if a step does not work on your Mac.
- **Propose an idea** with the idea form. Section 8 of the vision explains how close calls are decided.

## Ground rules

These apply to every change, in every lane.

- **License.** The repository is under the [Apache License 2.0](LICENSE): code, data files and documentation. The one exception is the code of conduct, which is adapted from the Contributor Covenant and credits it at the end. Unless you say otherwise, what you contribute is licensed under Apache-2.0 too, as section 5 of the license says.
- **Sign off every commit.** The project uses the [Developer Certificate of Origin](https://developercertificate.org/) (DCO). Your sign-off certifies that you wrote the change, or otherwise have the right to submit it under the project's license. There is no separate contributor agreement. Add the sign-off with `git commit -s`, which appends a line built from your git name and e-mail:

  ```
  Signed-off-by: Your Name <you@example.com>
  ```

  Forgot it? `git commit --amend -s --no-edit` fixes the last commit, and `git rebase --signoff main` fixes every commit on your branch.

- **No code from GPL projects.** Do not copy, adapt or translate source code from projects under the GPL or LGPL, including LuLu, Flowlight and Wireshark. Learn from their documentation and from observed behavior, never from their source while writing code for this project.
- **Dependencies.** Ask in an issue before adding one. A dependency must have a permissive license: MIT, BSD, ISC, Apache-2.0 or similar. Nothing third-party goes into the network filter or the helper. When a dependency or other third-party material that requires an attribution notice is added to this repository, its notice goes in the "Third-party attributions" section of [`NOTICE`](NOTICE).
- **License header.** Every source file starts with this line:

  ```swift
  // SPDX-License-Identifier: Apache-2.0
  ```

  Scripts carry the same identifier in their own comment syntax, on the line after `#!`. In a `Package.swift`, it goes on the line after `// swift-tools-version:`, which SwiftPM requires to come first. [`Scripts/check-license-headers`](Scripts/check-license-headers) checks this, and CI runs it on every pull request. To add a file type to the check, add its extension to the `HEADERS` table at the top of the script.

- **Written for a public reader.** No secrets, keys, tokens, signing material, personal data or private notes in code, comments, commit messages or issues. Logs and screenshots from your own Mac can contain user names, project names and host names, and the logs of a signed build name your Apple developer team. Remove them before you post. `Scripts/check` fails if a profile, a certificate, a key or a Team ID is committed ([Signing](#signing)).
- **Coding agents do not list your Mac's programs.** If you work here with Claude Code, the repository's [`.claude/settings.json`](.claude/settings.json) refuses `ps`, `pgrep`, `lsof` and `top` to the agent. A listing of what runs on a Mac names every program its owner uses, and an agent's output can end up in a commit message or a pull request. The rule stops what an agent types, not what a script starts, so builds and `Scripts/check` are unaffected. A test that needs a live process starts its own.
- **No claims the code cannot back.** Documentation describes what the code does today. A planned feature is labeled as planned. Wherever a page says what Sight can see, it also says what it cannot.
- **Watch software, never people.** Changes that would capture screen contents, keystrokes, the clipboard, messages or browsing history, or let Sight run hidden, are declined, whoever asks.
- **No telemetry.** The only network calls the app may make are its update and registry checks.

## Contribution lanes

Contributions fall into five lanes. They differ in how they are reviewed and in what you need to work on them.

| Lane | Examples | Review | Needs a paid Apple developer account |
|---|---|---|---|
| **Data** | A new agent fingerprint; a service for the knowledge base | One maintainer. Schema validation in CI is planned | No |
| **Docs and translations** | Guides, corrections, localized strings | One maintainer | No |
| **Logic packages** | Packet decoders, vitals sources, sentence templates, parsers | One maintainer. Tests required | No |
| **Interface** | Screens and components, built against demo mode | One maintainer. Must match the approved design | No |
| **Privileged code** | The network filter, the helper, the Endpoint Security extension | Two maintainers, after a design discussion in an issue. Maintainers only at first | Yes |

### Data

The agent registry and the service knowledge base decide how Sight describes software to the person at the Mac. That makes them the most valuable data in the project, and the easiest to poison.

- An agent fingerprint comes from the output of the project's probe tool on a real installation, pasted into the pull request. Never from memory or guesswork. The probe tool is [`Scripts/probe`](Scripts/probe/README.md); its README says what to run and which lines to paste.
- A service entry needs a public source for who operates the domain.
- A label cannot be bought. No payment, sponsorship or request from a vendor changes how a service or agent is described.
- Contributed data is untrusted input until a maintainer has reviewed it. Data files are to be signed only by the release process, never in a pull request.

### Privileged code

The network filter, the helper and the Endpoint Security extension will run with system privileges. A mistake there can cut off a Mac's network or weaken the protection the product exists to give. So:

- A change starts as a written proposal in an issue. Code follows once the design is agreed.
- Two maintainers review it. At first, only maintainers change this code.
- These paths, along with the policy, inter-process and update packages, the registry data and the project's workflows, are listed in [`.github/CODEOWNERS`](.github/CODEOWNERS) and need a maintainer's review.
- Never test a network filter on your main Mac. A faulty filter interrupts every app's network. Use a spare Mac or a virtual machine.

## Proposing a change

1. **Open an issue first** for anything larger than a small fix, so the approach is agreed before you spend time on it. Changes to privileged code, to the data schemas or to the vision always start as a written proposal in an issue.
2. **Fork the repository** and create a branch from `main`.
3. **Make the change**, with tests for any code, and update every public document that describes the behavior you changed. Run `Scripts/check` and `Scripts/check-license-headers` before you push.
4. **Commit with a sign-off** (`git commit -s`). Write commit messages a stranger can follow: what changed and why.
5. **Open a pull request** against `main`, fill in the template, and link the issue.
6. **CI runs on your pull request.** The required checks are "Check license headers" and "Build, lint and test". Two GitHub-hosted Macs share `Scripts/check`. The latter check waits for both and passes only when both have finished successfully. A compiler warning fails the build just as a failing test does. Look for the failing step under "Check app" or "Check spikes" and its logs in `check-logs-app` or `check-logs-spikes`. Pull requests from forks run without access to any secrets.
7. **A maintainer reviews it.** Expect questions. All changes to `main` arrive by pull request.

While `main` is red, only its repair is merged. `main` is red when a finished build of it has a failed step in one of its two Mac jobs.

A build of `main` that times out, is cancelled or gets no machine counts as not built. This holds even if only one Mac job is affected and the closing check reports a failure. After two builds of `main` in a row that did not finish, `main` is treated as red. The maintainer reruns the build and nothing is merged until a build of `main` has finished green. A build that a newer push replaced while it waited does not count either way, whether the workflow or the maintainer cancelled it. The newer push's build is the build of `main`. A build that has started is never cancelled for that. From 15 to 23 December 2026 this rule would have stopped merges six times.

`gh run list --branch main` shows the builds. One that was given no machine for a half can appear as failed, like a red one. Use `gh run view` with its number and look at both Mac jobs. A job that got no runner has no steps. The closing check alone cannot tell you why it failed.

## Building from source

If you only want to build the app and run it, [the build guide](docs/building-from-source.md) is shorter and goes step by step. This section is for changing the code.

What builds today is the app and the Swift packages from [the architecture](docs/engineering/architecture.md), some of them still empty. No Apple developer account is needed.

You need a Mac with Apple silicon, Xcode 27 or later, and three tools from Homebrew:

```bash
brew install xcodegen swiftformat swiftlint
```

Xcode must be the selected developer directory, not the Command Line Tools: SwiftLint needs it. If it is not, set `DEVELOPER_DIR` for the command rather than changing the system setting:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer Scripts/check
```

From the repository root, `Scripts/check` runs formatting (`swiftformat --lint`), lint (`swiftlint --strict`), the import rules between packages, the check that no signing material is committed, generating the Xcode project, a Debug build with no warnings, the tests of the app's own code (`Tests/App`, which never start the app), a look at the built app's signature (it must be the unsigned build described under [Signing](#signing)), and the build and tests of every package, of the probe tool (`Scripts/probe`), of the traffic lab (`Scripts/traffic-lab`), of spike S1's shared code and of spike S3's tools. The packages are built and tested a few at a time, beside the other steps, by `Scripts/check-packages`. Each package's results are printed whole, in a fixed order, once the other steps are done, and a package that fails has its last log lines printed, marked with its name. It runs as many at once as your Mac has cores, four at most, and starts the ones that take longest first. Set `SIGHT_CHECK_JOBS` to change how many.

To run just one job's work, use `Scripts/check --half app` or `Scripts/check --half spikes`. Run them in turn if using the same checkout. The first builds and tests the app and runs the general checks. The second checks the two spikes and tests the release scripts. Each lists the packages it leaves to the other. Both accept `--changed-since origin/main` after the half's name.

Each package has a time limit for building and the same limit again for testing. After it, the script ends the package's run, reports "gave up after N minutes" and goes on with the others. The limits and estimates for each half are at the top of `Scripts/check-packages`. GitHub stops a Mac job after 120 minutes, so a slow run can end before the script names a hung package.

Logs go to `.build/check-logs/`, and the packages' folders and builds to `.build/check-packages/`. Packages built in the same folder share what they build, so there a package could import a module its `Package.swift` does not declare and still build. The import rules (`Scripts/check-imports.swift`) are what hold every target to the dependencies its manifest declares. To fix formatting, run `swiftformat .`.

**Each package is tested in a folder of its own**, laid out like the repository, that holds only the files the package may read: its own, those of the packages it depends on without their tests, the files that these name in their Swift text, and everything outside `Packages/`, `App/`, `Tests/`, `docs/` and `Resources/` but the Markdown files at the top. `Scripts/package-files` makes the list. `Scripts/check` does this on your Mac, in CI and on `main` alike; `swift test --package-path Packages/<Name>` runs in the checkout itself, where every file is.

So **a test that reads a file outside its package can pass with `swift test` and fail in `Scripts/check`**. The output then says that the package ran in a folder of its own, and names the file if the log does. Add a line of its own to the test's file, with the path from the repository's top, and the file is there:

```swift
// Reads: docs/design/copy-guide.md
```

It can name a folder too, and a test that lists a folder outside its package must name that folder: otherwise it sees only the files that are there for another reason. Most reads need no such line, since the script finds a path that is written out, such as `"docs/design/copy-guide.md"`.

**A test that cannot read its file must fail.** One that reads it with `try?` goes on with nothing, and can pass with nothing tested. The lint rule `silent_file_read` refuses `try?` in front of one of Foundation's readers in a test, and `silent_nil_read` the readers that give `nil` by themselves: `contents(atPath:)`, `subpaths(atPath:)`, `enumerator(atPath:)` and `FileHandle(forReadingAtPath:)`. They are rules of reading: they catch the honest mistake and not a determined one, and they do not see a `try?` further away, a `catch` that gives back nothing, or `enumerator(at:)`, which walks a folder that is not there as an empty one. What catches a read that nobody declared is the folder, as long as the test fails without the file. If a file may be missing on purpose, end the line with `// may be missing: <why>`.

**A helper that gives a test its arguments must throw** when it cannot read its file: `@Test(arguments: try lines())`. Swift Testing asks for the arguments before the test starts, loses an issue recorded there, and passes a test that has no case. So `Scripts/check` fails a package in which a test found no case. It cannot see two forms that are close to it, so they rest on you: a helper asked in a test's condition (`.enabled(if:)`) must throw too, since the test is then skipped like any other, and so must one that gives only a part of the arguments, since the test then runs with the rest.

For a pull request, CI leaves out what the change cannot reach:

- the two steps that check spikes S1 and S6, when only files under `Packages/`, `App/`, `Tests/`, `docs/` or `Resources/` changed, which those steps do not read;
- the tests of each package that has none of the changed files on its list. A change to a file that is on every list, such as a script or a `Package.swift`, tests every package.

Each half reports omissions in place and counts them in its last line on success. Every build of `main` runs everything. To see what CI would do with your branch in one run, use `Scripts/check --changed-since origin/main`. Before a pull request, run `Scripts/check` with no option. It always runs everything.

CI runs the same script with pinned versions: Xcode 27.3, SwiftFormat 0.64.7, SwiftLint 0.65.1 and XcodeGen 2.49.0, set in [`.github/workflows/ci.yml`](.github/workflows/ci.yml). Homebrew installs the newest release of each tool, and a newer SwiftFormat or SwiftLint can format or lint differently. If formatting or lint passes on your Mac and fails in CI, or the other way round, compare the versions `Scripts/check` prints first with these.

**A test that starts a script gives it an environment of its own** (`env=` in Python), since GitHub sets variables that your Mac does not, and some scripts read them. Before you push a change to a script or its test, run the test once as you are and once with `GITHUB_ACTIONS=true CI=true` in front.

`Sight.xcodeproj` is generated from `project.yml` by `xcodegen generate`. Never edit it by hand or commit it. A single package builds and tests on its own with `swift test --package-path Packages/<Name>`. For `Packages/SightStore`, that command also fetches a repository inside GRDB's that no build of ours compiles, and so does a build in Xcode's own window. Our scripts leave it out, and [store.md §13](docs/engineering/store.md) says how to leave it out of the command too. That package's tests also have about 5,000 files open together, where a Terminal allows 256, so run `ulimit -S -n 10240` in the same Terminal first, as our scripts do for themselves.

A build of the project runs no script: no script phase, no build rule, no plugin of a package, and no action of a scheme. [`Scripts/check-update-key.swift`](Scripts/check-update-key.swift) refuses one, because a script in a build could give an app the address for updates and their key ([`docs/engineering/updates.md`](docs/engineering/updates.md) §3.3). Put a file into the app as a resource (`buildPhase: resources` in `project.yml`) or with a phase that copies files. A file that has to be made is made by a script in `Scripts/` and committed, as the design tokens are.

To build the app and know which commit a build came from, run `Scripts/build-app`. It generates the project, builds the Debug app, and records the short hash of `HEAD` in it, so the About panel (the "About 16x Sight" item of the app menu, shown while the main window is open) reads "Version 0.0.1 (1, 1371ed8)", with ", with local changes" added when a tracked file differs from that commit. It takes an optional derived-data folder (`Scripts/build-app .build/DerivedData`) and prints the built app's path as its last line. `Scripts/check` builds the same way. A build made without it, such as a plain `xcodebuild` or a build in Xcode, records nothing, and the panel shows the plain version, "Version 0.0.1 (1)". So does a build in a folder that is not a git checkout. The commit travels as a build setting passed on the command line, not through a script phase, and a build never changes a tracked file.

To build the app of a commit on `main` the way a release is built, but without a signature, and to compare it with somebody else's build file by file, see [releasing.md](docs/engineering/releasing.md).

The app starts in demo mode when it is launched with the argument `--demo` ([architecture §15.1](docs/engineering/architecture.md)). Demo mode supplies built-in sample vitals, connections and processes, with no extension, helper or permission. The meter, Glance and the window's Now and System sections show the sample vitals, and Glance, Now, Activity, Agents and Network show the sample day's agents and connections. The menu, and the main window's subtitle, say the app is in demo mode. The sample Mac is a laptop; add `--demo-no-battery` after `--demo` for the same sample day on a Mac without a battery, where Glance shows the disk in the battery's place. Add `--demo-hold` for the sample day at 09:40:13, with the prompt about its one held connection on screen for 24 seconds; nothing real is held. Add `--demo-sampled` for the same day as Sight sees it without a network extension: the addresses that the sample person's own programs reached, with no names and no amounts. Add `--demo-first-run` for the window that opens when Sight is first started; in demo mode it keeps nothing.

### Signing

**A fresh clone needs nothing.** Every build is signed to run on your Mac only (an "ad hoc" signature): no team, no provisioning profile and no entitlement that Apple grants. That is what `Scripts/build-app`, `Scripts/check`, a build in Xcode, and CI make. `Scripts/check` shows it on every run: its "Unsigned build" step looks at the app it built and fails if the app carries a team, one of those entitlements or an embedded profile. (A Debug build holds one entitlement, `get-task-allow`, which Xcode adds by itself.)

**Signing with your own team is optional.** It is only for trying a build that needs a team, and nothing in this repository depends on it:

1. Copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig`. Git ignores the copy.
2. Fill in your Team ID and the name of your certificate. Set only the keys the example lists; do not set `DEVELOPMENT_TEAM` or `CODE_SIGN_IDENTITY` yourself, in `project.yml` or in Xcode's Signing and Capabilities tab.
3. Run `Scripts/build-app --signed`. It signs the app with your team and with no entitlement, and ends by saying yes or no to whether the app is signed with a team, whether it is yours, and whether the app carries no entitlement. That includes `get-task-allow`, so a debugger cannot attach to this build. It prints nothing that Xcode says, since that can name your team or your certificate: a failed step is explained in the script's own words, with the name of a log under `.build/signed-logs` that only you can read. It builds into `.build/DerivedData-signed`, so it never replaces the unsigned build. It names no Mac as the build's destination (Xcode's Any Mac), so a development profile, once the app uses one, need not list the Mac you build on.

Only a build asked for signing on the command line (`SIGHT_SIGN=YES`, which `--signed` passes) reads that file. Xcode, `Scripts/check` and every other build ignore it, so keeping it does not change what they make. A linked git worktree has no copy of the file; copy or link it there. The file is [`Config/Signing.xcconfig`](Config/Signing.xcconfig), and [the architecture](docs/engineering/architecture.md) (§12) says how it works.

**Never commit signing material.** That means a Team ID, a certificate, a private key, a provisioning profile, a keychain, a certificate signing request, or `Config/Signing.local.xcconfig`. Git ignores their usual file types, and `Scripts/check-signing-material` (a step of `Scripts/check`) fails if any is tracked, if a Team ID stands where one is written, or, when your local file exists, if your own Team ID appears in any tracked file or in a commit message you have not pushed. For tests and documents, use a made-up Team ID that starts with `EXAMPLE`, such as `EXAMPLETM1`. If you want the check before every commit, you can add it as a pre-commit hook of your own: `Scripts/check-signing-material --staged`. What `Scripts/build-app --signed` prints names neither your team nor your certificate, but it ends with a path in your home folder. Its log, Xcode's own logs, and what a signed build in Xcode says do name your team, so never share them whole. `Scripts/inspect-profile PROFILE` tells you, in yes and no lines, what a provisioning profile gives (its kind, expiry, App ID, entitlements and app groups) without showing the team or any device, so its output is safe to paste.

**The network filter needs more, and is not supported for other teams yet.** Running it takes the Network Extension capability, an App ID and a provisioning profile under the team that signs it, and a spare Mac (never your main one). The project's own App IDs belong to the maintainer's team, so a build for your team would need other identifiers. How that works is decided with the first filter ticket. Until then, the filter is built and tested by the maintainers.

Planned, and not built yet:

- The connections of your own Mac in Now, Activity, Agents and Network, which 1.0 is planned to show with no extension and no developer account.
- Running the network filter needs a paid Apple developer account, for the Network Extension capability.
- The Endpoint Security extension needs an entitlement that Apple grants to a developer team on request.

## Security, conduct and the name

- Found a vulnerability? Do not open a public issue. Follow [SECURITY.md](SECURITY.md).
- Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).
- How decisions are made: [GOVERNANCE.md](GOVERNANCE.md).
- What forks, packagers and writers may do with the name: [TRADEMARKS.md](TRADEMARKS.md).
