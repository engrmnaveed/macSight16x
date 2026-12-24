# Releasing: how a version is built, and how to compare a build with it

Version 1.0 of 16x Sight is to be built and signed on the maintainer's Mac, not by GitHub ([decisions](../decisions.md) #172). So nobody but the maintainer sees it being made. What anybody can do instead is build the same commit with the same script, and compare the two builds file by file. This document says how both work.

**What there is today (M6-01, first piece):** the half of the script that needs no certificate. It builds the app from a commit on `main` and lists its files. No version has been released, and the half that signs, sends the app to Apple and packs it is not written. Asked for a release, the script says so and stops. The runbook for a release will be added here with that half.

## 1. The script

| Command | What it makes |
|---|---|
| `Scripts/make-release --unsigned v1.0.0 COMMIT` | The app of a version's tag, without a signature |
| `Scripts/make-release --unsigned COMMIT` | The app of any commit on `main`, tag or none |
| `Scripts/make-release v1.0.0 COMMIT` | A release. Not written yet |

`COMMIT` is all 40 characters. A tag is only a name, and can be moved to another commit; the script refuses a tag that is not at the commit given.

It needs Apple silicon, the version of Xcode that CI uses (27.3 today), the internet, and about 2 GB of free space. The script is part of what is built, so check the commit out in your clone first, and run it from there: a copy that differs by a byte from the commit's own is refused. The first commit that holds the script is the first it can build.

What it does, step by step, and everything it refuses, is at the top of [`Scripts/make-release`](../../Scripts/make-release). In short:

1. **The source.** It clones the public repository anew, so it builds what everybody can fetch. It refuses a commit that is not on `main`. For a tag it also asks the questions below.
2. **The tools.** It refuses another Xcode than CI's, and fetches the XcodeGen that CI uses, by its SHA-256.
3. **The build.** Release, for any Apple silicon Mac, with signing off, in new folders that only this run uses. A warning stops it, and so does a third-party package at another commit than the pinned one ([store.md](store.md) §13). Before the build and after it, the script digests every file of the checkout itself and holds each to the digest that the commit has of it; one that was changed, added or removed stops it. It does not ask git what changed, because a person's own settings can make git say that nothing did.
4. **The app.** It takes the app out of the archive, holds it to the address and the key for its updates, and writes the list of its files (§2).

**What it asks of a tag:**

- **The tag names the version** in that commit's `project.yml`, and `CHANGELOG.md` has a text under a heading with its three numbers alone, `## 1.0.0`.
- **The build number is above that of every other tag that begins with a v,** wherever its commit stands. Updates go by this number alone: whoever has an app with a higher one is never offered this one. One exception, for building an old version again without a signature: a later version on a later commit of `main` is left out, and the script says so. For a release there is none.
- **The version is its last candidate** but for the two numbers in `project.yml` and the change log, so that what people tried is what goes out. If no candidate was tagged, the script says so and goes on.
- **The app has an address and a key for its updates.** `project.yml` has a place for each, and only a build with the switch `SIGHT_UPDATES=YES` gets what stands there. The script passes the switch for a tag and for nothing else, so an app built from a commit alone never asks for an update. An empty place is refused with that reason, and one that the script cannot read with another, since a different person mends each. It then runs `Scripts/check-update-key.swift` of the same commit, on the sources and on the finished app.

**No tag passes these today:** there is no change log on `main`, and no updates yet (M6-02).

**What a tool is given.** Every tool gets an environment that the script makes: a fixed `PATH`, an empty home folder of the run's own, no settings of the caller's for git, and of the caller's own variables only the name, the folder for temporary files and `DEVELOPER_DIR`. Apple's tools are run by their full paths. What the script takes on trust is macOS, Python, and the Xcode that `DEVELOPER_DIR` names, of which it asks only the version.

**One thing on the Mac that a new folder does not shut out** is what Xcode remembers of the packages' manifests, in `~/Library/Caches/org.swift.swiftpm/manifests` of the account. We found no documented way to give a build its own. Xcode goes by an entry there only for a manifest at the very same path, so the names of the run's folders end with 16 random characters, and no entry from before the run fits.

**What it fetches:** the project's own repository; XcodeGen; GRDB's repository, and the one that GRDB has in it as a submodule, `swiftlyfalling/SQLiteLib`, which GRDB's commit pins and the app does not use (our builds take the system's SQLite); and each library that comes built.

**A library that comes built** is one whose publisher gives an archive of finished programs and not its sources. A manifest under `Packages/` names it by an address and a SHA-256. There is none on `main` yet; the update library will be the first. SwiftPM compares the SHA-256 when it unpacks the archive, and never looks at the unpacked files again: an app builds without a word from a copy in which a file was changed afterwards. So the script fetches the archive once more itself, and compares file by file, twice: what Xcode unpacked, and what lies in the finished app. Two things may be missing from the app, and nothing else: what only a compiler reads (`Headers`, `PrivateHeaders`, `Modules`), which Xcode leaves out, and the update library's two services, which the script takes out. A build in Xcode or by `Scripts/check` makes no such comparison.

What it leaves in `.build/releases/`:

- **`unsigned-v1.0.0/`**, or `unsigned-` and the first 12 characters of the commit: the app, `unsigned-files.txt` with its files, and `facts.txt` with the tag, the commit and the versions of the tools. The folder gets this name as the script's last act. After a refusal, an interrupt or a power cut there is none.
- **`work-…/`**: the archive and `log.txt`, with all that the tools said. The log names folders of your Mac, so do not post it whole. Delete the folder when you do not need it.
- **`unfinished-…/`** after a run that did not finish. Delete it.

**An app built this way is not a release.** Nobody's name is on it: it has only the signature that the linker gives every program for Apple silicon. Give it to nobody as 16x Sight ([TRADEMARKS.md](../../TRADEMARKS.md)).

## 2. Comparing two builds

```bash
python3 -I Scripts/compare-builds ONE OTHER
```

Each of the two is a built app or an `unsigned-files.txt`. Every file gets one of three answers: **the same**; **the same but for a named part**; or **different**, which includes a file that only one of the two has, and one that could not be decided. The command ends with 0 when no file is different and with 1 when one is.

The last line of a list, `# To compare:`, is one SHA-256 over everything that is compared. Two builds with the same line have no file that is different, so two people can compare by that line alone. When the lines differ, the lists say which file it is. The line also names the version of the tool that judged `Assets.car`. Two lines with two versions differ for that alone and say nothing: compare the lists.

**Today every comparison ends with a difference, at the app's icon.** Two builds of one commit are not the same files, and the icon's compiled catalog differs in a way that has no name below yet. So the script calls that one file different each time, and is right to. How it is to be judged has to be settled before the first version (what differs is in §3).

**The named parts.** Three parts are left out of the second SHA-256 that the list gives each file, and no other. The first two come out otherwise each time, even on one Mac, and the third when the two Macs have different builds of macOS:

| Name | Where | What is left out |
|---|---|---|
| `linker` | A program | The identifier the linker gives it (`LC_UUID`), and in the linker's own signature the digests of the program's pages, which cover that identifier. They are left out only when they are the right ones for this program. The rest of the signature is compared |
| `order` | An `Assets.car`, a compiled catalog. The app has two: its icon, and the colors, which are in `SightUI`'s bundle | The order in which the names of the appearances (light, dark, high contrast) were written. The names and what each stands for are compared |
| `macos` | An `Info.plist` | The build of macOS that made it (`BuildMachineOSBuild`) |

A file in which such a part does not stand where it is expected is compared whole, so a change of Apple's tools shows as **different** and not as the same.

**Of `Assets.car`, Apple's own tool is the judge,** since Apple does not document how the file is laid out. Two that differ are the same but for the order only when everything that `assetutil --info` says of them is equal. What our script reads in the file itself, known only from looking at our own files, is a second condition that can only refuse: the bytes that differ must lie where that order is written. When the tool gives no answer, or the file is laid out in another way, as after a change of Xcode, two that differ are different.

Of two that are different, the script says which case it met:

| What it says | What it means |
|---|---|
| more than the order of the appearances' names differs | The bytes that differ lie elsewhere too, as they always do in the icon's catalog, or the file is laid out in a way the script does not know |
| Apple's `assetutil` does not say the same of the two | A color or a picture differs, or something else that the tool names |
| not decided: `assetutil` is of one version on one Mac and of another on the other | `assetutil` is a part of macOS, and two versions of it may say two things of one file. So their answers are not compared |

**To decide the last case, compare the two files on one Mac,** where one tool answers for both. `python3 -I Scripts/compare-builds ONE.car OTHER.car` takes the two files alone. The one of your own build is in the app the script made. GitHub's build of a tag is to offer no app, only its list and the two catalogs (they come with the workflow, M6-01's third piece). First hold the SHA-256 of the file you downloaded to the first column of GitHub's list, so that you compare the file the list speaks of.

**A file that is different needs a person's reason, in writing.** No version is published while one is without ([decisions](../decisions.md) #182). That the two Macs have different versions of macOS is not a reason by itself: it says why the script could not decide, and not that the files hold the same. The reason names the file, what was compared on one Mac, and what differs.

**What a comparison shows, and what not.** When nothing is different, two machines made the same files from the same commit, but for the parts named. It does not show that the sources are good, and it says nothing about what is added afterwards: the signature, Apple's ticket and the disk image. It does not look at a file's permissions beyond whether its owner can run it, nor at extended attributes or empty folders. It is not what is called a reproducible build, in which the two would be the same byte for byte.

## 3. What was measured

The app of `4b8d6a06a`, the first commit on `main` with the app's icon, but with GRDB pinned by its commit. On December 24, 2026, it was built twice on one Mac with Xcode 27.3 by the build command of step 3, in two folders with names of different length. The app has 11 files, 20 MB.

| Files | Answer |
|---|---|
| Eight, `AppIcon.icns` among them | The same, byte for byte |
| The program | 48 of its 17.8 million bytes differ: the identifier, and the part of the linker's signature that covers it. Without the two, the same |
| The colors' `Assets.car` | 126 of its 39,256 bytes differ, and only the order of the appearances' names. Eight runs of Apple's compiler on the same colors gave eight different files, and `assetutil` said the same of all eight. There is no time in the file: the `Timestamp` that `assetutil` prints is the file's date on the disk |
| The icon's `Assets.car` | **Different.** 323 of its 1,458,408 bytes differ, in three places. 298 are in the names of seven pictures that Apple's compiler renders from the icon: each name holds an identifier made for that run, of a random part, the number of a process and a clock. 24 are the order of the appearances' names. One is a byte in the entry for the name `AppIcon`, which has one of two values at random; `assetutil` says nothing of it |

Until that afternoon the app had no icon, and only the program and the colors differed. Fifteen runs of Apple's compiler on the same icon gave fifteen different files. `assetutil` lists the pictures' names, and a digest of each picture that covers its name, so what it says differs each time as well.

Two different Macs have not been compared yet. A Mac with another version of macOS may differ in more than the third part above: `Assets.car` names a version of one of Apple's libraries, for one.

## 4. Changing the tools

The versions of Xcode and XcodeGen, and XcodeGen's SHA-256, stand in `.github/workflows/ci.yml` and in `Scripts/make-release`. `Scripts/test-make-release` fails when the two files do not say the same. The script also names the build of Xcode (`27C47`), which GitHub's list of what is on its machines gives. After a change of Xcode, compare two builds again before trusting the named parts of §2.

`Scripts/check` runs the tests of both scripts, with made-up repositories and stand-ins for the tools. They show what the scripts do with an answer, not that the real tools give it. One case runs `make-release` on this repository's own files as they are, with stand-ins only for what fetches and builds, so a file here that the script cannot read fails a test before anybody needs a release.
