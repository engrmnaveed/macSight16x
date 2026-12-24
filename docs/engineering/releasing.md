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

1. **The source.** It clones the public repository anew, so it builds what everybody can fetch. It refuses a commit that is not on `main`. For a tag it also asks that the tag names the version in `project.yml`, that the build number is above that of every earlier tag, that `CHANGELOG.md` has a text for the version, and that the app has an address and a key for its updates. **No tag passes these today:** there is no change log, and the app has no updates yet.
2. **The tools.** It refuses another Xcode than CI's, and fetches the XcodeGen that CI uses, by its SHA-256.
3. **The build.** Release, for any Apple silicon Mac, with signing off, in new folders that only this run uses. A warning stops it, and so does a third-party package at another commit than the pinned one ([store.md](store.md) §13), or a checkout in which any file was changed or added.
4. **The app.** It takes the app out of the archive and writes the list of its files (§2).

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

Each of the two is a built app or an `unsigned-files.txt`. Every file gets one of three answers: **the same**; **the same but for a named part**; or **different**, which includes a file that only one of the two has. The command ends with 0 when no file is different and with 1 when one is.

The last line of a list, `# To compare:`, is one SHA-256 over everything that is compared. Two builds with the same line have no file that is different, so two people can compare by that line alone. When the lines differ, the lists say which file it is.

**The named parts.** Two builds of one commit are not the same files. Two parts come out otherwise each time, even on one Mac, and a third when the two Macs have different builds of macOS. These three, and no other, are left out of the second SHA-256 that the list gives each file:

| Name | Where | What is left out |
|---|---|---|
| `linker` | A program | The identifier the linker gives it (`LC_UUID`), and the linker's own signature, which covers that identifier |
| `order` | `Assets.car`, the compiled colors | The order in which the names of the appearances (light, dark, high contrast) were written. The names and what each stands for are compared |
| `macos` | An `Info.plist` | The build of macOS that made it (`BuildMachineOSBuild`) |

A file in which such a part does not stand where it is expected is compared whole, so a change of Apple's tools shows as **different** and not as the same.

**Of `Assets.car`, Apple's own tool is the judge,** since Apple does not document how the file is laid out. Two that differ are the same but for the order only when everything that `assetutil --info` says of them is equal. What our script reads in the file itself, known only from looking at our own files, is a second condition that can only refuse: the bytes that differ must lie where that order is written. When the tool gives no answer, or the file is laid out in another way, as after a change of Xcode, two that differ are different.

`assetutil` is a part of macOS and also says its own version. So the lists of two Macs with different versions of macOS can say **different** of an `Assets.car` for that alone. To find out, compare the two apps themselves on one Mac: then one tool answers for both.

**What a comparison shows, and what not.** When nothing is different, two machines made the same files from the same commit, but for the parts named. It does not show that the sources are good, and it says nothing about what is added afterwards: the signature, Apple's ticket and the disk image. It is not what is called a reproducible build, in which the two would be the same byte for byte.

## 3. What was measured

`main` at `404378f09`, on December 24, 2026, built twice on one Mac with Xcode 27.3 by the build command of step 3, in two folders with names of different length. The app has nine files, 17 MB.

| Files | Answer |
|---|---|
| Seven | The same, byte for byte |
| The program | 47 of its 17.8 million bytes differ: the identifier, and the part of the linker's signature that covers it. Without the two, the same |
| `Assets.car` | 78 of its 39,256 bytes differ. Eight runs of Apple's compiler on the same sources gave eight different files. Each time only the order of the appearances' names was another, and `assetutil` said the same of all eight. There is no time in the file: the `Timestamp` that `assetutil` prints is the file's date on the disk |

Two different Macs have not been compared yet. A Mac with another version of macOS may differ in more than the third part above: `Assets.car` names a version of one of Apple's libraries, for one.

## 4. Changing the tools

The versions of Xcode and XcodeGen, and XcodeGen's SHA-256, stand in `.github/workflows/ci.yml` and in `Scripts/make-release`. `Scripts/test-make-release` fails when the two files do not say the same. The script also names the build of Xcode (`27C47`), which GitHub's list of what is on its machines gives. After a change of Xcode, compare two builds again before trusting the named parts of §2.

`Scripts/check` runs the tests of both scripts, with made-up repositories and stand-ins for the tools. They show what the scripts do with an answer, not that the real tools give it.
