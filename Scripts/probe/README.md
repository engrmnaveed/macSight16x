# probe

A small command-line tool for people who add an agent to the registry. It reads, for the processes you point it at, the facts a registry rule matches on (`docs/engineering/actors-and-agents.md` §3): where the program is, who signed it, and whether its file name is a shell or an interpreter. You run it on a Mac where the agent is installed. Nothing in the app depends on it, and it is not shipped with the app.

An agent fingerprint in a pull request comes from this tool's output on a real installation, never from memory or a guess (`CONTRIBUTING.md`, hard rule 8 in `CLAUDE.md`).

## What it reads, and what it never reads

For each process it reports, it reads:

| Fact | How |
|---|---|
| Place in the tree | The parent's id (`proc_pidinfo`, the short form) and the children's ids (`proc_listchildpids`). The report shows an index and the parent's index, not process ids |
| Executable path | `proc_pidpath`. Your home folder at the start of the path is shown as `~` |
| Signing identifier, team identifier | `SecCodeCopyGuestWithAttributes`, `SecCodeCopyStaticCode`, `SecCodeCopySigningInformation` |
| Platform binary, ad hoc signed | The same signing information: `kSecCodeInfoPlatformIdentifier` and the ad hoc flag in `kSecCodeInfoFlags` |
| Check against `anchor apple generic` | `SecCodeCheckValidity` on the running code, first on its own and then against that requirement (`SecRequirementCreateWithString`) |
| Shell or interpreter | The file name of the path, against a fixed list in `Sources/ProbeKit/KnownShells.swift` |

All of these are declared in the public SDK headers (`<libproc.h>`, `<sys/proc_info.h>`, `<Security/SecCode.h>`, `<Security/SecRequirement.h>`, `<Security/CSCommon.h>`). The probe needs no entitlement, no `sudo` and no permission prompt. It makes no network call and writes no file.

It never reads, and has no code that could read:

- a process's **arguments**, its **environment** or its **working directory** (they hold tokens and project names; hard rule 5);
- the list of every process on the Mac. It looks only at the processes you name, everything below them, and, with `--ancestors`, the chain above each. A process id of 0 or 1 is refused, since everything is below `launchd`;
- anything through an undocumented call (`docs/decisions.md` #15), such as the responsible-process function.

`Tests/ProbeKitTests/SourceRulesTests.swift` fails if a later change adds any of those, or an import other than Foundation, Darwin and Security.

### The requirement check

The requirement is the fixed text `anchor apple generic`, written in the source and never built from anything read. The result is one of:

| Printed | Meaning |
|---|---|
| `valid, anchored to Apple` | The signature validates and its certificate chain ends at an Apple root. That is true of Apple's own software, App Store apps and Developer ID software alike. It does not mean Apple made the program |
| `valid, not anchored to Apple` | The signature validates, but the chain does not end at an Apple root: ad hoc or self-signed |
| `invalid (status N)` | The signature failed to validate, or there is none. `N` is the system's status (for example -67062 for code that is not signed at all) |
| `could not be checked (status N)` | The check did not run to an answer, so nothing is said about the signature. `N` is the system's status when there is one |

### Shells and interpreters

A process that runs a script has the path of the interpreter, not of the script. `shell or interpreter: yes` says that a rule on the path alone cannot recognize the agent, and that the registry entry needs something else (for example the signature of a wrapper). The list is fixed in the source (shells such as `zsh` and `bash`, runtimes such as `node`, `python`, `ruby`, `bun`, `deno`, and launchers such as `env` and `sudo`, which run whatever they are given). A name that is a listed name and then a digit and anything after it is flagged too, so a version (`python3.12`), a free-threaded or universal build (`python3.13t`, `python3-intel64`) and a pre-release (`luajit-2.1.0-beta3`) all are. A name with no digit after the listed name (`python-example`) is not. The list is of what is known and cannot be complete, so `shell or interpreter: no` does not say a program is not one: read the entry's rules yourself too. The registry keeps the same list to refuse a path rule that names one.

## Build and run

It is its own Swift package, with no dependencies. No `sudo`.

```
swift build --package-path Scripts/probe -c release
PROBE="$(swift build --package-path Scripts/probe -c release --show-bin-path)/probe"
```

If Xcode is installed but is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the `swift` commands. Do not run `xcode-select`.

```
"$PROBE" [--ancestors] [--json] PID [PID ...]
```

| Option | Effect |
|---|---|
| `--ancestors` | Also report the chain above each process, up to `launchd`. Other processes that chain started are not reported |
| `--json` | Print one JSON document instead of text |
| `-h`, `--help` | Print the usage |

Up to 32 process ids, and up to 256 processes in a report. When a limit stops the report, it says so. The exit status is 0 when done, 1 when a process you named was not found (the report is still printed), and 2 when the command line could not be used.

To check that a build works, point it at itself. `exec` makes the shell become the probe, so `$$` is the probe's own id:

```
sh -c 'exec "$0" $$' "$PROBE"
```

`Scripts/check` builds and tests it with the rest of the repository. To run only its tests: `swift test --package-path Scripts/probe`.

## What the output looks like

This sample is made from invented values (`com.example.*`, team `EXAMPLETM1`, `/opt/example/...`). It is not from any real program.

```
probe output, format 1
requirement checked: anchor apple generic
Home folder shown as ~. Paths are cut at 1024 characters and identifiers at 256, and a cut is marked.
Read: executable path and code signature. Not read: arguments, environment, working directory.
3 processes listed.

[1] pointed at, parent not listed
    path:                 /opt/example/Applications/Example Agent.app/Contents/MacOS/example-agent
    signing identifier:   com.example.agent
    team identifier:      EXAMPLETM1
    platform binary:      no
    ad hoc signed:        no
    anchor apple generic: valid, anchored to Apple
    shell or interpreter: no

[2] descendant, parent [1]
    path:                 /opt/example/bin/node
    signing identifier:   com.example.node
    team identifier:      EXAMPLETM2
    platform binary:      no
    ad hoc signed:        no
    anchor apple generic: valid, anchored to Apple
    shell or interpreter: yes

[3] descendant, parent [2]
    path:                 ~/.example/bin/example-tool
    signing identifier:   example-tool-5555
    team identifier:      none
    platform binary:      no
    ad hoc signed:        yes
    anchor apple generic: valid, not anchored to Apple
    shell or interpreter: no
```

Each block starts with its index, why the process is listed (`pointed at`, `descendant`, `ancestor`) and the index of its parent. A fact the system would not give is printed as `not read (reason)`, never as an empty value or a `no`.

### JSON

`--json` prints the same facts as one document. Keys are in a fixed order, and `format` is the version of the layout.

| Key | Content |
|---|---|
| `format`, `requirement`, `limits` | Layout version, the requirement text, and the limits stated above |
| `ancestorsRequested`, `complete` | Whether `--ancestors` was given, and whether a limit kept processes out |
| `processes[]` | In tree order: `index`, `parentIndex` (or `null`), `role`, `path`, `signingIdentifier`, `teamIdentifier`, `platformBinary`, `adHocSigned`, `appleAnchor` (`validAndAnchored`, `validNotAnchored`, `invalid`, `couldNotBeChecked`, or `notRead`), `appleAnchorStatus`, `shellOrInterpreter`, `cut` (names of the fields that were cut) and `notRead` (field and reason, for what could not be read) |

A value that is absent is `null`: no team identifier, or a fact that was not read (then `notRead` says why).

### Text from other programs

Paths and identifiers are set by whoever made the program, so they are treated as untrusted. Before printing:

- A long path is cut at 1024 characters and an identifier at 256 (counting Unicode code points). A cut is marked in the text (`[cut at 1024 characters]`) and listed in `cut` in the JSON.
- Control characters, line and paragraph separators, direction controls, zero-width and other invisible characters, and every white space except an ordinary space are escaped, so that none reaches your terminal raw and a name cannot forge a line or read as another. Text shows them as `\u{1B}`, and a backslash as `\\`. JSON writes `\uXXXX` and reads back as the text that was read.

## Collecting a fingerprint

This is the step a person does, on a Mac where the agent is installed. Do it on your own Mac, as yourself.

1. **Install the agent the way its vendor documents.** Do not install anything with `sudo` for the probe's sake, and do not change system settings.
2. **Start it as you normally would**, and do enough for its helper processes to start (open a project, start a session).
3. **Find its process id.** In Activity Monitor, type the agent's name into the search box and read the PID column. Note the main process and any helper the vendor ships. For a command-line agent, the id of the agent's own process, not of your shell.
4. **Run the probe once for each of those processes**, or once with several ids:
   ```
   "$PROBE" PID
   ```
   Add `--ancestors` only when the registry entry needs to know what starts the agent, for example a launcher the vendor ships.
5. **Do it again for a second version** of the agent (an older or newer one, installed the way its vendor documents). Two versions show which facts stay the same (team identifier, signing identifier, the shape of the path) and which change. If a second version cannot be had, say so in the pull request.
6. **Paste the output into the pull request**, keeping the first line (`probe output, format 1`) and the blocks of the agent's own processes: the ones you pointed at, and the helpers the vendor ships. Leave out:
   - any block for another program: your terminal, your shell, the editor you started it from, tools the agent ran for you (`git`, `curl`, a compiler), anything you installed yourself;
   - everything else about other processes. Do not run the probe on processes that are not part of the agent, and do not add output from `ps`, `lsof` or the like.
7. **Say which agent, which versions and how each was installed** (the version as the vendor's own about screen or `--version` reports it, and the macOS version), so that a reviewer can repeat it.
8. **Before you post, read the paste once.** Your home folder is replaced by `~` only at the start of a path. A path elsewhere, such as `/Users/someone-else/...`, or an identifier that holds your name, is printed as it is.

Never fill a registry entry from anything but this output (`docs/engineering/actors-and-agents.md` §3: every `VERIFY` comes from a real installation).

## Layout

```
Package.swift
Sources/ProbeKit/   all the logic; reads the system only through the ProcessSource protocol
Sources/probe/      main.swift: the command line
Tests/ProbeKitTests Tests with invented records, a few live checks on the test runner's own process,
                    and SourceRulesTests
```

`ProcessSource` is the narrow protocol the probe reads the system through: the parent, the children, the executable path, the signature, and the home folder. `LiveSystem` implements it with the calls above. The tests give it invented records, so the tree building, the home-folder replacement, the cutting and escaping, and both output formats are tested without reading this Mac. Two live checks read only the test runner's own process and a child the test starts and stops, and assert only the shape of what the system says.
