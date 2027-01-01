# Releasing: how a version is built, and how to compare a build with it

Version 1.0 of 16x Sight is to be built and signed on the maintainer's Mac, not by GitHub ([decisions](../decisions.md) #172). So nobody but the maintainer sees it being made. What anybody can do instead is build the same commit with the same script, and compare the two builds file by file. This document says how both work.

`Scripts/make-release` has two halves. The first needs no certificate. It builds the app from a commit on `main`, checks that the app is what a release must be, and lists its files. A workflow has GitHub do the same for a version's tag, to compare with (§2). The second signs the app, has Apple notarize it, and packs it into a disk image (§6). **No version has been released, and the second half has never run with a real certificate.** It was tested with stand-ins for Apple's tools. What only a first run can show is marked **Verify** in §6.

## 1. The script

| Command | What it makes |
|---|---|
| `Scripts/make-release --unsigned v1.0.0 COMMIT` | The app of a version's tag, without a signature |
| `Scripts/make-release --unsigned COMMIT` | The app of any commit on `main`, tag or none |
| `Scripts/make-release v1.0.0 COMMIT` | A release: the signed and notarized disk image. Only the maintainer can make one (§6) |
| `Scripts/make-release --trial COMMIT` | The same of a commit without a tag, to try the way. It is never published (§6) |

`COMMIT` is all 40 characters. A tag is only a name, and can be moved to another commit; the script refuses a tag that is not at the commit given.

It needs Apple silicon, the version of Xcode that CI uses (27.3 today), the internet, and about 2 GB of free space. The script is part of what is built, so check the commit out in your clone first, and run it from there: a copy that differs by a byte from the commit's own is refused. The first commit that holds the script is the first it can build.

What it does, step by step, and everything it refuses, is at the top of [`Scripts/make-release`](../../Scripts/make-release). In short:

1. **The source.** It clones the public repository anew, so it builds what everybody can fetch. It refuses a commit that is not on `main`. For a tag it also asks the questions below.
2. **The tools.** It refuses another Xcode than CI's, and fetches the XcodeGen that CI uses, by its SHA-256.
3. **The build.** Release, for any Apple silicon Mac, with signing off, in new folders that only this run uses. A warning stops it, and so does a third-party package at another commit than the pinned one ([store.md](store.md) §13). Before the build and after it, the script digests every file of the checkout itself and holds each to the digest that the commit has of it; one that was changed, added or removed stops it. It does not ask git what changed, because a person's own settings can make git say that nothing did.
4. **The app.** It takes the app out of the archive, takes out what Sight does not use, holds the libraries in it to their archives, refuses an app that is not what a release must be (§4), and holds it to the address and the key for its updates. After that nothing in the app is changed but by its signatures. Then it writes the list of its files (§2).

Without a signature that is all. For a release and a trial, §6 says what comes then.

**What it asks of a tag:**

- **The tag names the version** in that commit's `project.yml`, and `CHANGELOG.md` has a text under a heading with its three numbers alone, `## 1.0.0`.
- **The version and the build number are above those of every other tag that begins with a v,** wherever its commit stands. Updates go by the build number alone. So whoever has an app with a higher one is never offered this one, and whoever has a later version with a lower one would be offered this older one. A candidate comes before its own version and after every earlier one: `v1.0.0-rc.2` is refused once `v1.0.0` is there, and so is `v1.0.5` once `v1.1.0` or a candidate of it is. In 1.x there is no release on an older line. One exception, for building an old version again without a signature: a later version on a later commit of `main` is left out, and so is the build number of every listed tag (below). The script says so. For a release there is none.
- **Every tag that begins with a v names a version,** as `v1.0.0` or `v1.0.0-rc.1`. While there is one that does not, such as `v1.0.0-beta.1`, nobody can say what comes before what, and no tag is built. A name can also have a letter in it that nobody sees, such as a hard space from a page it was pasted from. So whenever a tag stops another, the script prints its name in plain characters, with every other byte as `\x` and two digits.
- **A tag on the list of those that do not count has no version,** here and where candidates are asked about. **For a release its build number counts all the same:** an app with that number may have been made and handed on, nobody can see that afterwards, and another number costs nothing. For a build without a signature the script only says which number the listed tag has. A tag can be pushed by mistake when a version is out already, on an earlier commit too. That version's script cannot be mended any more and the tag stays, so otherwise nobody could ever build the version again and compare it. If a listed tag points at nothing that has a number, that is said too, and stops nothing. The list is `Config/tags-that-do-not-count.txt`, and every tag in it has a day and a reason. The script says each time which tag it left out, when it was listed and why. It reads the list on `main` as it is now, and not in the version's commit, since a tag can be pushed by mistake after that commit. It builds nothing from a listed tag. When a listed tag is there, it also asks GitHub for the project's published releases, and stops if one of them has such a tag, or if GitHub gives no answer that it understands: people may have that version, so it counts. A release that was deleted on GitHub cannot be seen any more. Whoever adds a line answers for that.
- **The version is its last candidate** but for the two numbers in `project.yml`, the change log and the list of tags that do not count, so that what people tried is what goes out. If no candidate was tagged, the script says so and goes on. That a version with a new first or second number has a candidate first is a rule for the person who releases, and not one the script holds.
- **The app has an address and a key for its updates.** `project.yml` has a place for each, and only a build with the switch `SIGHT_UPDATES=YES` gets what stands there. The script passes the switch for a tag and for nothing else, so an app built from a commit alone never asks for an update. An empty place is refused with that reason, and one that the script cannot read with another, since a different person mends each. It then runs `Scripts/check-update-key.swift` of the same commit twice: on the sources before the build, and with `--release` on the finished app, since only the app itself shows what a build put into it. A no from either stops the run.

**No tag passes these today:** there is no change log on `main`.

**Before tagging**, check that the notes can go into the XML list. From the root of the commit you plan to tag, run the following check. It quotes the text as the writer does. On success it prints nothing. If it reports an invalid character, remove it from the indicated line of `CHANGELOG.md` and check again before tagging. A bell, a form feed and U+FFFF are examples.

```sh
python3 -I - <<'PY'
from pathlib import Path
from xml.etree.ElementTree import fromstring
from xml.sax.saxutils import escape
fromstring("<notes>" + escape(Path("CHANGELOG.md").read_text(encoding="utf-8")) + "</notes>")
PY
```

**When a tag was pushed by mistake,** as `v1.0`, or `v10.0.0` for `v1.0.0`, it would stop every version, or every one below it. Do this:

1. Publish nothing from it, and leave it on GitHub where it is. A `v` tag is not moved and not deleted, since whoever fetched it still has it.
2. If nothing was published from it, and no build of it was in the list of versions that the app asks for its updates, open a pull request that adds a line for it to `Config/tags-that-do-not-count.txt`: the tag as the script printed it, the day and the reason. The file says how a line is written.
3. Look at the build number that `project.yml` has at the mistaken tag. If that of the version you are about to release is not above it, raise it in the same pull request.
4. When that is on `main`, start the script again. If the version's own tag was there already and its build number is high enough, the tag stays as it is. If the number was raised, the version needs a new tag: a candidate its next number, a version the next one, with the old tag on the list too.

If something was published from it, it counts, and the next version gets a number and a build number above it. A listed tag's number is used up: `v1.0.0`, pushed too early and listed, is followed by `v1.0.1`. A tag at the right place whose build is refused needs no line. The next candidate or the next version goes above it, with a higher build number.

**What the release script and the check of the updates must agree on.** Whoever changes one of the two reads this first:

- **What the check starts must be on its `PATH`.** It has XcodeGen make the project, and XcodeGen does not come with macOS. So `make-release` gives it macOS's own four folders (`/usr/bin:/bin:/usr/sbin:/sbin`) and, as the last, the folder of the XcodeGen it fetched by its SHA-256. If the check is to start any other program that is not macOS's, `make-release` must hand it that one too, or every tag is refused. `Scripts/test-make-release` reads the names of the programs out of the check itself, so it fails when one is missing. It finds them by the way the check writes them, `of: ["name", …]`.
- **Which files may name the settings.** The check refuses the names of the updates' build settings, `SIGHT_UPDATES` among them, anywhere but in documents and in the files of its list `mayNameTheSwitch`. `Scripts/make-release` passes that switch and reads the two places, and `Scripts/test-make-release` holds it to that. So both are in the list.

**What a tool is given.** Every tool gets an environment that starts empty and that the script fills: a fixed `PATH`, an empty home folder of the run's own, no settings of the caller's for git and one of ours (what it leaves out, below), and of the caller's own variables only the name, the folder for temporary files and `DEVELOPER_DIR`. No other variable reaches a tool, whatever it is called. The one that matters most is `XCODE_XCCONFIG_FILE`: it names a file whose build settings win over all others, so it could switch the updates on and give them another address with no file of the repository changed. Apple's tools are run by their full paths. What the script takes on trust is macOS, Python, and the Xcode that `DEVELOPER_DIR` names, of which it asks only the version. One exception, for a release and a trial alone: a tool that needs the maintainer's keychains gets the account's own home folder, since macOS keeps there the list of keychains that it searches. No tool that fetches, builds or looks at the app gets it.

**What it does not shut out.** The script does not protect against somebody who can already change files in your account. New folders and an empty environment keep out what lies there by accident. Four things they do not keep out:

- **What Xcode remembers of the packages' manifests,** in `~/Library/Caches/org.swift.swiftpm/manifests` of the account. We found no documented way to give a build its own. Xcode goes by an entry there only for a manifest at the very same path, so the names of the run's folders end with 16 random characters, and no entry from before the run fits.
- **The account's own folders for Xcode and SwiftPM.** They are read although the home folder the tools are given is empty. A mirror for a package's address, set in `.swiftpm/configuration`, was used in a trial. Xcode's record then names the mirror, and the script refuses it as another address than the pinned one. Xcode's preferences belong here too. The script names the build folder, the packages' folder and the archive itself, and what a tag's updates are switched on with, and those go before the preferences. Whether a preference can carry any other build setting we have not verified. The one place we know of where Xcode's settings hold names with a value each is the list under Locations, in the tab Custom Paths ([Apple's help](https://help.apple.com/xcode/mac/current/en.lproj/deva52afe8a4.html)). Apple's page says that it is for files outside a project's folder, and does not speak of build settings. That an entry there reaches a build is not verified by us, and neither is that it does not. So whoever makes a release looks first that this list is empty. What counts for the updates is asked of the finished app. For any other setting of the account, what would find it is GitHub's build of the same tag (§2), made on a machine that does not have this account.
- **Where Apple's tools are found.** `git`, `swift` and `xcodebuild` in `/usr/bin` look up the real tool in a file named `xcrun_db`, in the account's folder for temporary files. The script takes that file on trust.
- **What runs in the build itself.** The compiler runs code of the commit and of its packages, as you. So the script keeps in memory what it compares with, the digests of the checkout and of every archive it fetched, from before any of that has run. Two things that such code can do, no step sees. It can change the app's own program while it is built, since there is nothing pinned to hold that program to: in a trial the script ended with a yes on every line. And code that goes on running after the build can change the app after the last look at it. What finds either is a build of the same commit made elsewhere, and the comparison of the two (§2): on GitHub's machine, and on a second Mac. It finds nothing if the same happened there too, as it would if the code is in the commit or in one of its packages and does the same everywhere. Against that there is only the review of both.

**What it fetches:** the project's own repository; XcodeGen; GRDB's repository; each library that comes built; and, only when a tag that does not count is there, GitHub's public list of the project's releases.

**What it leaves out:** GRDB has another repository in it as a submodule, `swiftlyfalling/SQLiteLib`, for builds with an SQLite of their own. Ours take the system's, and compile nothing of it. git is told not to fetch it, here as in every script of ours that builds, so that every build of the app is made from the same files. Step 3 refuses a checkout of GRDB that has anything in that submodule's folder ([store.md](store.md) §13).

**A library that comes built** is one whose publisher gives an archive of finished programs and not its sources. A manifest under `Packages/` names it by an address and a SHA-256. There is one, the update library Sparkle ([updates.md](updates.md)). SwiftPM compares the SHA-256 when it unpacks the archive, and never looks at the unpacked files again: an app builds without a word from a copy in which a file was changed afterwards. So the script fetches the archive once more itself, and compares file by file, twice: what Xcode unpacked, and what lies in the finished app. Two things may be missing from the app, and nothing else: what only a compiler reads (`Headers`, `PrivateHeaders`, `Modules`), which Xcode leaves out, and the update library's two services, which the script takes out. A build in Xcode or by `Scripts/check` makes no such comparison.

What it leaves in `.build/releases/`:

- **`unsigned-v1.0.0/`**, or `unsigned-` and the first 12 characters of the commit: the app, `unsigned-files.txt` with its files, and `facts.txt` with the tag, the commit and the versions of the tools. The folder gets this name as the script's last act. After a refusal, an interrupt or a power cut there is none.
- **`release-v1.0.0/`**, or `trial-` and the first 12 characters of the commit: the disk image, `SHA256SUMS`, and the same two files. The list is of the app as it was before the signature, since only that can be compared with another build. `facts.txt` also has the disk image's name and SHA-256.
- **`work-…/`**: the archive and `log.txt`, with all that the tools said. The log names folders of your Mac and, of a release, the team, the certificate that signs it and the notary profile, so do not post it whole. Of the account's other certificates it has the number alone. Delete the folder when you do not need it. Keep a published version's archive: a crash report of that version can be read only with it.
- **`unfinished-…/`** after a run that did not finish. Delete it.

**An app built this way is not a release.** Nobody's name is on it: it has only the signature that the linker gives every program for Apple silicon. Give it to nobody as 16x Sight ([TRADEMARKS.md](../../TRADEMARKS.md)).

## 2. Comparing two builds

```bash
python3 -I Scripts/compare-builds ONE OTHER
```

Each of the two is a built app or an `unsigned-files.txt`. Every file gets one of three answers: **equal**, byte for byte; **equal but for a named part**; or **different**, which includes a file that only one of the two has, and one that could not be decided. The command ends with 0 when no file is different and with 1 when one is.

The last line of a list, `# To compare:`, is one SHA-256 over everything that is compared. When two builds have one and the same such line, no file is different, so two people can compare by that line alone. When the lines differ, the lists say which file it is. The line also names the version of the tool that judged `Assets.car`. Two lines with two versions differ for that alone and say nothing: compare the lists.

**GitHub's build, to compare with.** When a tag that begins with a v is pushed, the workflow "Build to compare with" (`.github/workflows/build-to-compare.yml`) has one of GitHub's machines build the app by the same command, `Scripts/make-release --unsigned`. It does so too when `main` gets a change to `Scripts/make-release`, to one of four scripts that it runs (`check-app-packages`, `check-release-app`, `check-update-key.swift`, `compare-builds`), to `project.yml`, or to the workflow itself. And a maintainer can start it by hand. The page of such a run shows the facts of the build and the list. For download there is `to-compare`, kept for 90 days:

- `unsigned-files.txt`, the list, and `facts.txt`, with the tag, the commit and the versions of the tools;
- `catalogs/`, with each `Assets.car` and the icon's `AppIcon.icns` at the path they have in the app, for the two cases below that need the files themselves.

There is no app in it, on purpose: people would take it for a release.

**We have not tried to get it without signing in to GitHub.** GitHub's page on such downloads says: "Read access to the repository is required to perform these steps." The list is also on the run's page. Whether that page is shown without a sign-in is not verified by us either. A release's own page is to carry the list too.

**When the build does not go through,** the run offers the script's `log.txt` for 7 days, and nothing else. A build may take 75 minutes. Whether GitHub counts one that it stops then as failed or as cancelled, its pages do not say. So the step that puts the log aside runs in either case.

To hold your own build to it:

```bash
python3 -I Scripts/compare-builds .build/releases/unsigned-v1.0.0/unsigned-files.txt to-compare/unsigned-files.txt
```

GitHub runs the workflow as the tag's commit has it, so that file is a part of what you rely on. No version's tag has been built there yet.

**Before a version's tag is pushed,** whoever releases does this:

1. Start the workflow by hand on `main`, while the version's commit is the newest there, and wait until that run has gone through. Changes that start no run by themselves can make a build fail too: one to `App/Info.plist`, or to a package's pin. This run builds the commit alone. What the script asks of a tag only (§1), such as `Scripts/check-update-key.swift`, is tried first by the version's candidate, if it has one.
2. Push the tag alone. GitHub's page on what starts a workflow says that no event is created when more than three tags are created at once, so GitHub would build none of them.

**The named parts.** Two builds of one commit are never equal in every file. Four parts are left out of the second SHA-256 that the list gives each file, and no other. The first three come out otherwise each time, even on one Mac, and the fourth when the two Macs have different builds of macOS:

| Name | Where | What is left out |
|---|---|---|
| `linker` | A program | The identifier the linker gives it (`LC_UUID`), and in the linker's own signature the digests of the program's pages, which cover that identifier. They are left out only when they are the right ones for this program. The rest of the signature is compared |
| `order` | An `Assets.car`, a compiled catalog. The app has two: its icon, and the colors, which are in `SightUI`'s bundle | The order in which the names of the appearances (light, dark, high contrast) were written. The names and what each stands for are compared |
| `icon` | The icon's `Assets.car` | That order, a part of the names of seven pictures, and one byte (see below) |
| `macos` | An `Info.plist` | The build of macOS that made it (`BuildMachineOSBuild`) |

A file in which such a part does not stand where it is expected is compared whole, so a change of Apple's tools shows as **different**.

**Of `Assets.car`, Apple's own tool is the judge,** since Apple does not document how the file is laid out. Two that differ are equal but for a named part only when everything that `assetutil --info` lists of them is equal. What our script reads in the file itself, known only from looking at our own files, is a second condition that can only refuse: the bytes that differ must lie in the parts left out. When the tool gives no answer, or the file is laid out in another way, as after a change of Xcode, two that differ are different.

**The icon's catalog is never equal byte for byte,** and each time two of them pass, the script says so and says what it did not compare. So does the list, and `make-release` with the line to compare by. What is left out, besides the order:

- **In the names of seven pictures, a part that Apple's compiler makes anew each time.** The compiler renders the icon in seven sizes, and puts a random identifier, the number of a process and a clock into the name of each picture: at most 59 characters, 413 in all. `assetutil` lists the names, and digests of the pictures that cover them. So it is asked about a copy in which those parts are blanked. They are found by their whole shape, and all seven must be there, once each.
- **One byte beside the icon's name.** It is one of two values at random. As far as we can tell it says whether the name leads to the seven rendered pictures or to the icon's three layered forms. Every catalog holds both kinds, and both are compared. `assetutil` reports nothing of the byte. macOS drew the icon the same with either value (§3). It is left out only between the 17 bytes that stand around it, and only with one of those two values.

Everything `assetutil` lists of the two copies must be equal, each picture's digest among it, and so must every other byte of the files. A test changes the project's own icon by one small step at a time, and its catalog by one byte, and each change is found: a picture, a mark of one unit in the drawing, a color, the opacity, an image's name, the icon's name.

**What this hides.** Whoever made one of the two builds could have chosen the characters in those names, some 400 of them, digits and the letters A to F only, which of its two values that one byte has, and the order of the appearances' names. We know of nothing that reads those characters.

**Measured with Xcode 27.3 alone** (§3). With another compiler, a name of another shape or a third value of the byte is different by itself. That is not enough to rely on: before the first release made with a new Xcode, these parts are measured again (§5).

Of two catalogs that are different, the script says which case it met:

| What it says | What it means |
|---|---|
| more than the order of the appearances' names differs, or more than the parts left out of the icon's catalog | The bytes that differ lie elsewhere too, or only one of the two files is one that can be run. Of the icon's catalog in a list, the script cannot say more. When the two are alike in whether they can be run, it points here: it may be the case after this one |
| 3 of the 7 pictures that the compiler drew differ, at 512, 1024 and 1024 pixels; in the rest of the file nothing differs but the parts left out (or other numbers) | Said of the icon's catalog alone, and only when the script has both files. `assetutil` lists everything else alike. The file consists of numbered blocks, and the ones that differ are those of these pictures and no other. Outside the blocks nothing differs but the places that follow from their lengths, and nothing stands there that is not due. Of a picture's own block the script says only that it differs: that can be the pixels, or what stands beside them |
| Apple's `assetutil` does not list the two alike | A color or a picture differs, or something else that the tool names |
| not laid out as this script expects, or not listed by Apple's `assetutil` | One of the two could not be judged, as after a change of Xcode |
| only one of the two holds the icon's pictures | One is the icon's catalog and the other is not |
| not decided: `assetutil` is of one version on one Mac and of another on the other | `assetutil` is a part of macOS, and two versions of it may say two things of one file. So their answers are not compared |

**To decide the last case, and to learn which of the icon's pictures differ, compare the two files on one Mac,** where one tool answers for both. `python3 -I Scripts/compare-builds ONE.car OTHER.car` takes the two files alone, and compares their bytes. Whether a file can be run, which a catalog should not be, stands in the lists and does not show here. The one of your own build is in the app the script made. GitHub's is in `catalogs/`, at the path it has in the app. First hold the SHA-256 of the file you downloaded to the first column of GitHub's list, so that you compare the file the list speaks of.

**A file that is different needs a person's reason, in writing.** No version is published while one is without ([decisions](../decisions.md) #182). That the two Macs have different versions of macOS is not a reason by itself: it says why the script could not decide, and nothing of what the files hold. The reason names the file, what was compared on one Mac, and what differs.

**The icon's two files can be different between two machines, and nothing need be wrong.** They are `Contents/Resources/Assets.car` and `Contents/Resources/AppIcon.icns`. Apple's compiler draws the icon in several sizes while the app is built, and on another machine a few pixels can come out one step of a color apart (§3). The comparison cannot tell such a pixel from one that somebody changed. So it says **different**, and ends with 1. Of the catalog in a list, and of `AppIcon.icns`, it cannot say what differs, and points to this part of this page.

**Every other file was equal, or equal but for a named part, on the two machines we compared:** the program, the libraries, the license and the notices, the data and the settings. If one of those is different in your comparison and both builds used the same Xcode, please tell us. For the colors' catalog, compare the two files on one Mac first (above).

**Before a version is published, the reason for the icon's two files is written anew,** with both files of each kind on one Mac. GitHub's are in `catalogs/`, and one's own are in the app the script made:

- **For the catalog,** what `Scripts/compare-builds` says of the two, and the figures of `swift Scripts/measure-icons.swift ONE.car OTHER.car`: in how many pixels the pictures differ at each size, and by how many steps of a color at most. If the first says that more than such pictures differs, it is another case, and needs another reason.
- **For `AppIcon.icns`,** the figures of `swift Scripts/measure-icons.swift ONE.icns OTHER.icns`, and a person looking at the two files themselves, opened side by side, as in Preview.
- **For both,** from the lists: the sizes of the two files, and that each is a `file` there and not an `executable`. What the two scripts say of two single files shows neither. Something else in the place of the picture of 1,024 pixels that AppKit does not give, or put in beside the pixels, changes neither those words nor those figures, but it can show in the size. On the two machines we compared, the catalogs' sizes were 48 bytes apart, and those of `AppIcon.icns` two.

`Scripts/measure-icons.swift` asks AppKit for the pictures: for the image named `AppIcon` in a bundle that holds the catalog (`Bundle.image(forResource:)`), and for the image in an `.icns` file (`NSImage`). Of the catalog's seven pictures AppKit gives five, not the one of 128 pixels and only one of the two of 1,024. The reason says so. No figure makes a file equal. What we have seen so far is one pixel at 512 and seven at 1,024, each by one step (§3). Of figures far above these, the cause has to be found first. A reason from an earlier version is not used again.

**The icon that macOS draws for the app shows nothing of the pictures that the compiler drew.** It was the same with other pictures in the catalog, and with an `AppIcon.icns` that held no icon at all (§3). Presumably macOS draws it from the layered icon, which is in the catalog too. So nobody's look at the app in Finder is a part of the reason.

**What a comparison shows, and what not.** When nothing is different, the files that two machines made from one commit are equal but for the parts named, and no more than that may be said of them. It does not show that the sources are good, and it says nothing about what is added afterwards: the signature, Apple's ticket and the disk image. It does not look at a file's permissions beyond whether its owner can run it, nor at extended attributes or empty folders. It is not what is called a reproducible build, in which the two would be equal byte for byte.

## 3. What was measured

The app of `4b8d6a06a`, the first commit on `main` with the app's icon, but with GRDB pinned by its commit. On December 24, 2026, it was built twice on one Mac with Xcode 27.3 by the build command of step 3, in two folders with names of different length. The app has 11 files, 20 MB.

| Files | Answer |
|---|---|
| Eight, `AppIcon.icns` among them | Equal, byte for byte |
| The program | Equal but for `linker`: 48 of its 17.8 million bytes differ |
| The colors' `Assets.car` | Equal but for `order`: 126 of its 39,256 bytes differ. Eight runs of Apple's compiler on one set of colors gave eight different files, and `assetutil` listed all eight alike. There is no time in the file: the `Timestamp` that `assetutil` prints is the file's date on the disk |
| The icon's `Assets.car` | Equal but for `icon`: 323 of its 1,458,408 bytes differ. 298 are in the names of the seven pictures, 24 are the order of the appearances' names, and one is the byte beside the icon's name |

Until that afternoon the app had no icon, and only the program and the colors differed. Ten runs of Apple's compiler on one and the same icon gave ten different files, all equal but for `icon`. Over 28 runs, some with other options or on a changed icon, the one byte had each of its two values 14 times.

**Whether the icon looks the same with either value of that byte** was tried on the same day, with macOS 27.2.1 on one Mac. The compiled catalogs were put into copies of the app, and macOS was asked for each copy's icon (`NSWorkspace.icon(forFile:)`) at 16, 32, 128, 256 and 512 points, for a plain and a Retina display, twice each. No app was opened.

| What was compared | Pictures | Result |
|---|---|---|
| Ten catalogs of ten compilations, four with one value and six with the other; two with nothing but the byte changed; two without `AppIcon.icns` | 280 | Equal, but for the note below |
| Thirty copies that differ in the byte alone, in mixed order, three times | 1,800 | Equal, but for the note below |
| Sixteen such copies in each of the five other looks: dark, tinted dark and light, clear dark and light | 1,600 | Equal, but for the note below |
| To see that the trial finds a difference: an icon with another background | | Different in every look |

The note: of the copy that macOS drew first in a round, a picture or two were sometimes off by a few steps of a color in a few pixels: at 16 points, by at most three of 256 steps, and once at 128 points, by four. That happened with either value of the byte, and at 16 points the odd picture was the same for both, bit for bit. So it is not the byte's doing.

A second trial on the same day, made anew by whoever reviewed the first, says more. The first copy drawn in a round was off in the same way when all copies in it were one and the same file: that is the drawing's own noise. And with a third value in the byte's place, one that leads to nothing in the file, macOS drew the same picture. So what draws an app's icon does not seem to go by this byte at all.

**Two machines were compared on December 25, 2026,** with the app of `382e62e8d`, which has 65 files. One was GitHub's, with macOS 27.0.1 (26A434): the first run of its workflow (§2). The other was a Mac with macOS 27.2.1 (26B131). Its app was built by the build command of step 3 and put through step 4, not by a whole run of the script. Both had Xcode 27.3 (27C47).

| Files | Answer |
|---|---|
| 58: all 52 of the update library, `LICENSE`, `NOTICE`, the two data files, `PkgInfo`, and a file that GRDB brings | Equal, byte for byte |
| The program | Equal but for `linker` |
| The three `Info.plist` that Xcode writes | Equal but for `macos` |
| The colors' `Assets.car` | Not decided from the two lists, since `assetutil` was 1010 on one machine and 1011.4 on the other. With both files on one Mac: equal but for `order` |
| The icon's `Assets.car` | **Different.** The file consists of 95 blocks. Without what `icon` leaves out, 91 are equal, one holds the order of the appearances' names, and three hold pictures that Apple's compiler drew: the icon at 512 pixels, and twice at 1,024. In the first, one of 262,144 pixels differs, and in the other two 7 of 1,048,576, each by one of 256 steps of a color. The layered icon and the smaller pictures are equal |
| `AppIcon.icns` | **Different.** GitHub's is two bytes longer. In what it differs is not known, since GitHub's build did not offer that file then |

With both of the icon's catalogs on one Mac, `Scripts/compare-builds` says: "3 of the 7 pictures that the compiler drew differ, at 512, 1024 and 1024 pixels; in the rest of the file nothing differs but the parts left out". The pixels were first counted by a one-off script that is not part of this repository and read a layout that Apple does not document. `Scripts/measure-icons.swift`, which goes by what AppKit draws, gives the same for the five pictures it gets: none at 32, 64 and 256 pixels, one at 512 and seven at 1,024, by one step.

**That answer was tried on the same two catalogs with something planted in one of them:** 5 MB of random bytes behind the file, 16 zeros behind it, and one bit changed, two at random in each of the 92 blocks that do not hold those three pictures. 180 of these 184 bits, the 5 MB and the zeros got another answer. The other four bits lay in the blocks of three other pictures, and the answer then counted one picture more.

**What macOS draws for an app was no help.** On the same day, whoever reviewed the comparison put such files into made-up bundles and asked macOS 27.2.1 for the icon of each (`NSWorkspace.icon(forFile:)`, ten sizes; no app was opened):

| What was put in | What macOS drew |
|---|---|
| The three pictures that differ, replaced by those of a recolored icon | The same icon |
| The recolored icon's `AppIcon.icns`, one that holds a few words and no icon, or none | The same icon |
| To see that the trial finds a difference: the whole recolored icon | Different at every size |

"The same" is but for a few bytes by one step at 16 points, which two copies of one bundle show too. Presumably macOS draws the layered icon.

So the icon's two files can be different between two machines although the sources and Xcode are the same. Each of the two repeated itself on that day. On the Mac, seven compilations of this icon gave the same pictures and the same `AppIcon.icns` each time. GitHub's workflow was run a second time, for the same commit and on the same image (`xcode-27-arm64`, version 20261216.0451.1), and its list ended with the same line to compare by: between those two builds no file was different, the icon's two included. So what differed that day lay between the two machines, and not between one build and the next. Two runs on one image say nothing about another image or another day. What makes the difference is not established: the two machines have neither the same macOS nor, as far as we know, the same graphics hardware. We found no option of the compiler that leaves these pictures out.

## 4. What a release's app must be

`Scripts/check-release-app` looks at the app that step 4 took out of the archive, before anything is signed. It asks seven questions, prints a yes or a no for each and, under a no, what is wrong. One no stops the release.

| Question | What gets a no, for example |
|---|---|
| Its `Info.plist` says what the source says, and nothing else | Another version, build number, identifier, copyright line or commit; local changes; another icon, or one that is not in the app; a file in Apple's binary form, where a key that stands twice is read in two ways; a key that neither `App/Info.plist` nor `project.yml` sets, unless it is one Xcode always adds |
| Its libraries are, file for file, the ones in the pinned archives | A byte changed, a file more, a file missing |
| The one other program in it is the app's own, for Apple silicon alone | A second program, whatever its name, place or permissions; a script; a half for Intel; another oldest macOS than the one in `project.yml` |
| It loads libraries from macOS and from inside the app alone | A folder of the Mac it was built on among the places it looks in, as a Debug build has; a load command that the script does not know, since one can name a library in a new way |
| It holds what the source puts into it, and nothing else | A file more, a file missing, one that is not byte for byte the source's; a system extension, a helper, a service, a file for `launchd`, a provisioning profile, a link; a file or folder that others than its owner may change; a file that macOS can read before `Info.plist` |
| The license and the notices are in it | See below |
| No file of ours names a folder of the Mac that built it | A path under `/Users` |

What the app is held to is read from the commit's own files, so a new version number or a new setting needs no change to the script. What the build was given on its command line is told to the check in the same words, `NAME=VALUE`, and goes before what `project.yml` sets, as it does for Xcode; that is how it knows whether this app should have an address for its updates. Something new in kind does need a change: when a version brings a system extension, the script has to be told.

**What lies in the app is a closed list,** read from the commit's own files. A file in `project.yml` with `buildPhase: resources` must be in the app byte for byte, and so must a file that a package's manifest copies (`.copy("…")`); for a package that is fetched, the check reads the build's own checkout of it, at the pinned commit. What Apple's tools make out of a source is asked for by its name: `Info.plist`, `PkgInfo`, the program, the icon's two files, and `Assets.car` for a manifest's `.process("….xcassets")`. Whether two builds have the same in those is for the comparison (§2). `project.yml` and the manifests have other ways to put a file into an app, a whole folder or one that is worked on first. The check does not guess at them. It says that it could not check, and the ticket that brings such a file teaches it.

**A file can speak before `Info.plist`,** so that the app names another version, and another address for its updates, than the file that everybody reads. This was tried on December 24, 2026, with macOS 27.2.1, on made-up app folders. A small program asked each for its version with `Bundle.object(forInfoDictionaryKey:)`:

| Where the other version stood | Which version macOS gave |
|---|---|
| `Resources/InfoPlist.strings`, `Resources/InfoPlist-macos.strings`, `Resources/InfoPlist.loctable`, or `InfoPlist.strings` in `Resources/en.lproj` or `Resources/Base.lproj` | The other |
| `Contents/Info-macos.plist`, also written `info-macos.plist` | The other. macOS did not read `Info.plist` at all |
| `Info.plist` in `Resources`, beside `Contents` or in `Support Files`; `Info-macosx.plist`, `Info-iphoneos.plist`, `Info~macos.plist`; `version.plist`; `InfoPlist.strings` beside `Info.plist` or beside `Contents`; `InfoPlist.stringsdict` | The app's |
| The settings and the strings of a bundle or a framework inside the app | The app's: they speak for that bundle alone |
| A preferences file with the app's identifier for its name, in `Resources` or in `Contents/Preferences` | The app's |

The check refuses every one of them in the app, and a file named `InfoPlist` with any ending, `Info.plist` or `Info-….plist` also when the sources ask for it. A version with texts in a second language would bring such a file on purpose, and has to teach the check what may stand in it. The program can hold an `Info.plist` too, in a section of its own; that is refused as well. The pinned libraries are left out: each of their files is the archive's.

The libraries are held to their archives twice, by two scripts that do not lean on each other: `make-release` compares with what it kept in memory from before the build, and this check with the archives themselves, by the SHA-256 in the manifests.

**The programs of a library that comes built** may be for Intel too, and may name the folders their publisher built them in. This exception is for the bytes of the pinned archive, and not for a name or a place: a program that differs from the archive's by one byte is held to every question, wherever it lies.

**The license and the notices.** The app carries two texts, byte for byte the repository's: `Contents/Resources/LICENSE` and `Contents/Resources/NOTICE`. The repository's `LICENSE` is Apache's published text, byte for byte (compared with `https://www.apache.org/licenses/LICENSE-2.0.txt` on December 24, 2026). It is never edited, and the check holds it to that text's SHA-256. `NOTICE` holds our copyright line, and the name, the address and the license of everything third-party in the app. The check asks that it names the address of every package and library that a manifest under `Packages/` names, that it holds the whole license of each, and that its copyright line is the one the app shows. The license of a package that is built from its sources is compared byte for byte with the file `LICENSE` in the build's own checkout, at the pinned commit; in the license of a pinned archive, spaces and line ends do not count. A package that another package brings is refused until somebody has looked for its license and named it. A manifest can name a package in more ways than the check reads, and so can `project.yml`, which may name our own packages alone. For a way it does not know, the check says that it could not check, and not yes.

```bash
python3 -I Scripts/check-release-app --source PACKAGES
```

This form needs no app, and asks what can be asked before there is a release. `PACKAGES` is the folder `SourcePackages` of a build of the same commit, for its checkouts. `Scripts/check` runs it after it has built the app. So a pull request that brings a package without its notice, shortens a license, or moves a pin to a version with another license fails there, and not at a release. The license of a library that comes built is compared only with its archive, so only in a release.

**What a yes does not say:** that the app was made from the commit (the other steps of `Scripts/make-release` see to that, and §2 lets anybody check it), that the sources are good, what the program opens while it runs, or anything about a signature.

## 5. Changing the tools

The versions of Xcode and XcodeGen, and XcodeGen's SHA-256, stand in `.github/workflows/ci.yml` and in `Scripts/make-release`. `Scripts/test-make-release` fails when the two files do not say the same. `.github/workflows/build-to-compare.yml` names the Xcode as well, and `Scripts/test-build-to-compare` holds it to CI's. The script also names the build of Xcode (`27C47`), which GitHub's list of what is on its machines gives.

**A new Xcode means measuring again, before the first release made with it:** build the app twice, compile the icon ten times, look at every byte that differs, and write the result into §3. `ICON_MEASURED_WITH` in `Scripts/compare-builds` names the version the icon's parts were measured with. `Scripts/test-compare-builds` fails when the release script asks for another, so that the change cannot be forgotten. Do not raise that number without the measurement. If the new Xcode adds a key of its own to `Info.plist`, or a load command of a new kind to the program, the check of §4 refuses the app until somebody has looked at it and put it on the check's list.

**The list of tags that do not count keeps its place, its name and the way its lines are written.** The script of a version that is out already reads that file on `main` when somebody builds the version again.

**A new Xcode or a new macOS can also change what Apple's signing tools say.** The script knows some reasons for a failed step by the tools' own words (`REASONS` in `Scripts/make-release`, and `reason` in `Scripts/build-app` for a development build). Most were read out of the tools of Xcode 27.3 and macOS 27.2. A sentence of ours says no more than the tool's words do, and names both when they can mean two things. When the words change, the script says that it does not know the reason and points to its log.

`Scripts/check` runs the tests of all three scripts, with made-up repositories and stand-ins for the tools. They show what the scripts do with an answer, not that the real tools give it. The cases on the project's own icon are the exception: they ask Xcode's compiler and `assetutil`, and run only with the Xcode that was measured. So do those of `Scripts/measure-icons.swift`, which stand with them in `Scripts/test-compare-builds`. Three cases run `make-release` on this repository's own files, with stand-ins only for what fetches and builds: as they are, by their commit alone; with a made-up version, a change log and what a tag needs; and with an app that lacks its notices, which must be refused. The check of §4 is the real one in all three. So a file here that the script cannot read, or a version in `project.yml` that it would refuse, fails a test before anybody needs a release. The workflow has a test too, `Scripts/test-build-to-compare`: it holds what may start the workflow, that its token can only read, and what it offers, and it runs the workflow's own steps with the same stand-ins. Only a run on GitHub shows that GitHub does what the file asks.

## 6. Making a release

Only the maintainer can do this, on their own Mac and at its terminal. A release carries the maintainer's name ([decisions](../decisions.md) #179). The owner signs and notarizes it on that Mac (#172).

`Scripts/make-release` uses the Developer ID certificate and notary credentials in the owner’s login keychain. The owner keeps the separate key that signs updates after publication in the same keychain.

**The first signed and notarized trial is still ahead.** **Verify** marks what we have yet to confirm on the Mac.

### 6.1 What is set up once

Whoever signs and notarizes other apps of the same team on this Mac has the first three already.

1. **The certificate:** a Developer ID Application certificate of the project's team, with its key, in the login keychain. There must be exactly one that is valid: with none the script stops, and with two it stops as well and picks neither (§6.5). Certificates of other teams and of other kinds may lie beside it, and so may one that has ended. Only the holder of the developer account can make one, from Apple's newer authority, G2:
   - In Keychain Access, choose Certificate Assistant > Request a Certificate From a Certificate Authority, and save the request to the disk. This makes the private key, in the login keychain (**Verify**).
   - Sign in to the developer account at <https://developer.apple.com/account>. Under Certificates, add one of the kind Developer ID Application, choose G2, and give the page the request.
   - Fetch the certificate and open it. Keychain Access puts it beside its key.
   - Delete the request and the fetched file. The certificate ends after a time, and then all of this is done again.
2. **Apple's own certificate,** "Developer ID Certification Authority" (G2), is in a keychain that the account searches. `codesign` needs it to finish a signature. Apple offers it at <https://www.apple.com/certificateauthority/>.
3. **The credentials for Apple's notary service,** which `notarytool` keeps in the login keychain under a name, the notary profile. If there is one for the same team already, nothing has to be made: tell the script its name with `--notary-profile NAME` at each run. Without that, the script asks for `sight-notary`. To make one, first make an app-specific password for the Apple Account on Apple's page, <https://account.apple.com>: it is shown once, and can be withdrawn there at any time. Then:

   ```bash
   xcrun notarytool store-credentials sight-notary
   ```

   The tool asks for what it needs, one after the other: the path of a key for App Store Connect, which is left empty here; the address of the Apple Account; the app-specific password; and the Team ID. Give it nothing more on the command line, since that stays in the shell's history. The script takes a name of plain letters, digits, dots, hyphens and underscores that does not begin with a hyphen, and refuses any other.
4. **The team,** in `Config/Signing.local.xcconfig` of the clone that the script is run from ([CONTRIBUTING.md](../../CONTRIBUTING.md), "Signing"). Git ignores that file. The script looks for the certificate of this team, and holds every signature to it. A second worktree has no copy of the file.
5. **The update key lives in the login keychain.** The keychain is open as long as the owner is logged in. Other programs running as the owner can ask to use the key during that time. [Updates](updates.md) §§3.3–3.4 describe the public key and its check.

   Sparkle 2.10.1’s `generate_keys` stores the key as a generic password for `https://sparkle-project.org` under the account given by `--account` (default `ed25519`) and sets no access list. Its `-p` prints the public key, `-f` imports a key and `-x FILE` writes the private key to a plain file without any confirmation of its own. `sign_update` can read that item or take a key from a file or standard input.

   On 1 January 2027, the owner made the key on one Mac running macOS 27.2 and removed `generate_keys` from the key’s list of always-allowed apps. macOS asked for permission before `sign_update` used the key. **Verify** whether macOS lets `generate_keys` read the key silently by default, and whether it asks at every later use. What was seen shows neither. With automatic access, another program running as the owner could use `generate_keys` to export the key silently.

   On `main` at the root of the reviewed checkout, the owner starts with a **new** folder. Stop if `.build/update-key-tools` already exists. SwiftPM checks the archive against the checksum in `Packages/SightUpdates/Package.swift` but can reuse an unpacked tool without checking it again.

   ```sh
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift package --package-path Packages/SightUpdates --scratch-path .build/update-key-tools resolve
   ```

   Once that succeeds, the owner makes the key in the login keychain. Run this command only once. Replace `ALIAS` with a new name and use that name again below and in §6.4 step 6.

   ```sh
   .build/update-key-tools/artifacts/sightupdates/Sparkle/bin/generate_keys --account ALIAS
   ```

   Immediately remove `generate_keys` from the key’s list of always-allowed apps and require a prompt for each use. In Keychain Access, under the login keychain, open the item for `https://sparkle-project.org` with the name you gave as `ALIAS`. Under Access Control, take `generate_keys` off the list, have it confirm before allowing access, and save (**Verify** the names of these places). For each expected request from `sign_update`, choose **Allow** once. Never choose **Always Allow**. Choose **Deny** for any request you did not just cause, and for one that names another program than `sign_update`. The one exception is `generate_keys`, once, while you make a backup with `-x` yourself.

   Now sign the check text with the tool from the same folder. macOS has to ask before `sign_update` uses the key. If it doesn’t, stop and look at the item’s list. Open the item once more in any case and see that `generate_keys` is not on it.

   ```sh
   .build/update-key-tools/artifacts/sightupdates/Sparkle/bin/sign_update --account ALIAS -p Config/Updates/key-check.txt
   ```

   The owner sends the lead two lines, the public key and the signature. Neither is secret. The lead puts them in `project.yml` and `Config/Updates/key-check.signature` respectively. Before approving the pull request the owner compares all 44 characters of the key there with their own.

   If you make a backup with `-x`, the file is the private key in plain text. Keep the copy on disconnected media, never in a synced folder or the repository. Delete the export from the disk where you wrote it.

   `Scripts/make-version-list` uses the same account name. It gives `sign_update` the file to sign, no key file and empty standard input. It opens, locks and changes no keychain and never sees the private key.

**When signing with Developer ID.** While you are logged in, programs running as you can reach the key in your login keychain. That includes the code of the commit and its packages during a build (§1). When macOS asks whether `codesign` may use the key, follow these two rules.

- **Choose "Allow", and not "Always Allow".** "Allow" answers for one signature. After "Always Allow" macOS should not ask again for this key (**Verify**): any program of the account can then have `codesign` sign with it, on any day, and no question shows it. That holds as well if it was chosen once for another app. To take it back, open the key in Keychain Access, and under Access Control take `codesign` off the list (**Verify**).
- **Choose "Deny" for every question about the key that comes before the script has written "Now the app is signed".** The script has no use for the key until then.

**Where you are asked for a password or for Touch ID.** All of it is **Verify**. The login keychain's password is the Mac account's, unless somebody gave it another:

| When | Who asks | For what |
|---|---|---|
| Steps 1 and 3, on Apple's pages | The page, in the browser | The password of the Apple Account and the code that Apple shows on another device. The browser may offer Touch ID in their place |
| Step 3, at the terminal | `notarytool` | What step 3 names. Nothing shows as the app-specific password is typed |
| A run, at each signature | macOS, in a window that names `codesign` | Whether it may use the key, and with that the login keychain's password. **Four times one after the other, once the app is built, and a fifth time for the disk image, only after Apple's answer about the app.** That can be hours later. After "Always Allow" the window does not come |
| A run, in step 6 and again in step 7 | macOS, in a window that names `notarytool` | Perhaps nothing, since `notarytool` put the credentials there itself. If the window comes, it asks whether `notarytool` may use them. **Choose Allow**, with the login keychain's password. It can come at each of three calls: as the app is sent, as the script waits for Apple's answer, and as it fetches Apple's log; and at the same three for the disk image. With "Deny" at one of the first two the run ends. Denied as Apple's log is fetched, the run goes on and says that Apple's notes could not be fetched (§6.5) |
| Once for the check text, and twice in each run of `Scripts/make-version-list` | macOS, in a window that names `sign_update` | Whether it may use the update key, and with that the login keychain's password. **Choose Allow**, never "Always Allow" |

`Scripts/make-release` asks for no password and sees none. If a window names another program than `codesign` or `notarytool` during that script’s run, choose Deny and look at what it is. Sparkle signs updates in a separate step after publication (§6.4).

### 6.2 A trial, before the first tag

A trial signs and notarizes the app of a commit on `main`, as a release does, but asks nothing about a tag, a change log or updates. It is there so that the first answer from Apple, which can take days for a new developer, does not come in the week of a release. **It is never published and given to nobody:** it is a real, notarized app with the maintainer's name on it. Its disk image begins with `TRIAL-`, and it never asks for an update.

```bash
git switch --detach COMMIT
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer caffeinate -i Scripts/make-release --trial COMMIT
```

If the credentials for the notary service are stored under another name than `sight-notary` (§6.1), that name goes with it. For a profile named `example-profile`, which is a made-up name, the second line is:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer caffeinate -i Scripts/make-release --trial COMMIT --notary-profile example-profile
```

Before it, look that the list of Custom Paths in Xcode's settings, under Locations, is empty (§1). `caffeinate -i` keeps the Mac from going to sleep by itself for as long as the run takes. A laptop sleeps all the same when it is closed, and a login keychain can be set to lock then.

**Once, before the first trial: does Ctrl-C reach a program behind `caffeinate`?** Its manual says that it starts the command as its child, and nobody has tried it with this script (**Verify**). This line changes nothing:

```bash
caffeinate -i python3 -c 'import os, signal; print(signal.getsignal(signal.SIGINT), os.getpgrp() == os.tcgetpgrp(0)); raise SystemExit(3)'; echo $?
```

It must print `<built-in function default_int_handler> True`, and `3` below it.

- **`True` is missing:** Ctrl-C does not reach the script there. Start the script without `caffeinate -i` in front, and let `caffeinate -i` run by itself in a second Terminal window. End it there with Ctrl-C when the run is over.
- **Anything else stands before `True`:** nothing to do. Ctrl-C is ignored there, and a run that signs takes it back.
- **There is no `3`:** the script's exit status is lost there. Go by what the screen says.

To stop a run, press Ctrl-C once and wait for the line "REFUSED: interrupted". While waiting for a tool or between tries to staple a ticket, the script notices Ctrl-C within about a second. Ending a tool or closing the disk image can take longer. The tools that were running have ended by the time the line appears. The prompt can come back before that line does.

**When to be at the Mac.** At the start, for the few seconds until the script has said that there is exactly one certificate. After the build, which takes some minutes, for the first four questions, and the ones about `notarytool` if they come. And once Apple has answered about the app, for the fifth. `codesign` waits for four hours at a question, and then the run ends: all of it begins anew. A question about `notarytool` has less time: an hour as something is sent, and ten minutes as Apple's log is fetched.

**What the first trial has to show** (**Verify**, each):

- that the script finds the certificate in the login keychain and `codesign` signs with it, and how often macOS asks whether it may, and for which password; and whether macOS asks about `notarytool` at all;
- that `notarytool` answers in the form that the script reads, and that a ticket can be stapled right after a yes;
- that macOS takes the finished image, and the app in it, for notarized (`codesign --check-notarization`);
- that a Mac which has never run Sight opens the app from the image with no detour through System Settings. The script does not ask macOS's own judge of downloads, `spctl`, since that tool can also change a Mac's security settings and no script of ours calls it. So a person tries it.

**What a trial cannot show: that an update works.** The app of a trial has no address and no key for updates, so it never starts the update library's two programs, `Autoupdate` and `Updater.app`. The trial shows that they carry our signature and that Apple notarized them, and not that they do their work with it. For that, one app with updates switched on has to replace itself with a newer one, and that takes two such builds (M6-02). Nor does a trial go through what step 1 asks of a tag, since it has none.

### 6.3 What the second half does

Before the four steps of §1, in step 0, the script asks macOS which certificates this account can sign with (`security find-identity -v -p codesigning`), in the keychains where `codesign` looks too. It takes the one valid Developer ID Application certificate of the team that `Config/Signing.local.xcconfig` names. With none, or with more than one, it stops before anything is fetched or built. It keeps that certificate's SHA-1 in memory, from before any code of the commit has run, and `codesign` is given that and no name. What macOS answers names every certificate that you can sign with, for whomever. The log gets none of that but how many lines there were and how many certificates fit.

After the four steps, on the very app that they looked at:

| Step | What it does | What stops it, for example |
|---|---|---|
| 5, the signatures | Signs the programs one by one, from the inside out: in the update library `Autoupdate`, `Updater.app` and the library itself, then the app. Each gets the hardened runtime, Apple's time stamp and no entitlement. Then it asks `codesign` about each | A "Deny", or a question that nobody answers; a program in the app that is not on that list; anything in the app that changed beside the signatures; a signature that is not a Developer ID one of the team, or lacks the hardened runtime or the time stamp; an entitlement |
| 6, the notarization | Sends the app to Apple, waits for up to four hours, has Apple's reasons or notes written to the log, and staples the ticket to the app | A no from Apple, no answer in time, or anything in the app that changed beside the ticket |
| 7, the disk image | Makes an image with the app and a link to Applications, signs it, and has it notarized and stapled too | As above |
| 8, the last look | Asks the finished image for its team, its notarization and its ticket. Opens it, read-only and where nobody sees it, and compares the app in it, file for file, with the one of step 6. Asks that app for its signatures and its notarization again. Writes `SHA256SUMS` | Any no; another file in the image |

**What it does with the keychains.** It asks the one question of step 0, and has `codesign` and `notarytool` use what lies there. It opens none, locks none, changes no setting of one and names none to a tool, however a run ends. `Scripts/test-make-release` holds it to that in every case, those that fail or are interrupted among them. So the script leaves every keychain as it was. What you answer macOS can change one: "Always Allow" changes who may use the key, and a password opens a keychain that was locked.

**What is sent to Apple:** the app and the disk image, to the notary service; for each signature a digest, to the time stamp server, without which Apple notarizes nothing; and the question for each ticket. Nothing is published.

**When a step fails,** the script says at which step and why, in its own words, when the reason is one it knows: the key could not be used, a question that nobody answered, no time stamp, no credentials or ones that Apple does not take, an agreement that is missing, no connection, a full disk. Otherwise it says that the log has it. It never prints the team, the certificate, the notary profile's name or a line of a tool. It mends nothing: the next run begins at step 1.

### 6.4 A release

1. Check the notes as in §1 before tagging and do what §2 asks before pushing. Push the tag alone.

   Check too that nobody else can come to answer at the address of the list of versions: HTTPS only, no shared host, and no name that still points at a hosting service no longer in use. A list can't be forged, but whoever answers there can slow Sight down and keep the news of a version back ([updates.md](updates.md) §4.4).
2. Take the tag and the commit from the message that announces them, and not from GitHub's page: the script holds the one to the other.

   ```bash
   git switch --detach COMMIT
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer caffeinate -i Scripts/make-release v1.0.0 COMMIT
   ```

   §6.2 says when to be at the Mac, and when `--notary-profile NAME` goes with it.

3. Compare `unsigned-files.txt` with that of GitHub's build of the same tag, and write the reason for every file that is different (§2). One's own `Assets.car` and `AppIcon.icns`, for the comparison on one Mac, are in the app of the work folder's archive, as they were before the signature.
4. Open the disk image on a Mac that has never run Sight.
5. Only then publish in the browser. Attach the disk image, `SHA256SUMS` and `unsigned-files.txt`. Take the image's digest from `SHA256SUMS` and link the run in §2. A release that is out is never changed.

   **Draft release page. The owner has not approved this wording.**

   > ### 16x Sight [version] · build [number]
   >
   > For Apple silicon and macOS [minimum] or later.
   >
   > [Plain-text changes and known limitations for this version.]
   >
   > Download [image.dmg] and SHA256SUMS to the same folder. The image’s SHA-256 is `[digest]`.
   > Run `shasum -a 256 -c SHA256SUMS` there. If the check fails, don’t open the image. If it passes, open the image and drag the app to Applications.
   >
   > Built from tag [tag] at commit [40 characters] with Xcode [version and build] on macOS [version and build]. Signed by Muhammad Naveed and notarized by Apple (both the app and the disk image).
   >
   > The app’s files before signing were compared with GitHub’s unsigned build of this tag [run]. The attached unsigned-files.txt lists the files compared.
   > [Count] matched byte for byte. [Count] matched after allowing for [actual linker, catalog and macOS differences by file]. [Count] differed.
   >
   > [For each difference give the file, both sizes, executable status, what was checked on one Mac and why it differs. For icons include pixel counts, maximum color change, visual comparison and which sizes couldn’t be inspected.]
   >
   > The comparison excludes release signatures, Apple’s tickets, the disk image, extended attributes, empty folders and permissions beyond the owner’s execute bit. See docs/engineering/releasing.md §2 at this commit to repeat it.

6. **For a final release only**, write the list that Sight asks about updates. A candidate never goes on it. It shares the final’s display version and Sight has no channel a person could join to try candidates. An installed candidate can still receive the final by its higher build number.

   Keep the finished folder from step 2. Stay at the tagged commit, with the same Xcode and local signing settings. Be logged in on the Mac whose login keychain has the update key, and stay there, since macOS asks twice when the script signs (§6.1 step 5). In Terminal replace `TAG` and `COMMIT` with the same tag and full commit, `ALIAS` with the update key’s account name and `FILE` with your own copy of the last published list. Use `--first` only if no list has ever been published, except as a last resort below.

   ```bash
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer Scripts/make-version-list TAG COMMIT --account ALIAS --first
   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer Scripts/make-version-list TAG COMMIT --account ALIAS --previous FILE
   ```

   As the person releasing, use `--never-listed TAG` only when you know that a final was published but never appeared on a list because listing it failed. Name each such final once, on the next successful run, even with `--first` if needed. The command signs the gaps into the list and carries them forward, so if anything is missing at or before the last listed version, stop and check your copy.

   The command checks the tag and commit on `main`, the two scripts against the tag, and the public releases through the last page. The tag must be the newest final. It downloads that release’s disk image and `SHA256SUMS` and checks both against the finished files. It repeats the signature, notarization and ticket checks on the image, opens it read-only and asks the app inside for its signatures, notarization and release settings. The match to the finished image carries forward step 8’s comparison of the app’s files.

   The command quotes the notes from the tag’s `CHANGELOG.md` as plain text. Sight shortens them for display. After building the reader and checking the earlier list, the command signs the downloaded bytes and then the list. Allow each use individually. It verifies both signatures with the key in the app, and has Sight read the signed result on this Mac ([updates.md](updates.md) §4.4). **Verify** on the first run that the pinned signing tool gives both raw signatures and the reader confirms the result. Tests use stand-ins for signing and release services.

7. Only on success, publish `.build/releases/list-TAG/appcast.xml` unchanged on Pages. The command publishes nothing. Compare the served file byte for byte with the finished one. Stop and investigate any difference. Keep your own copy of the file you published apart from the place that serves it.

**If you finished a list here but never published it**, pass that tag’s `.build/releases/list-TAG/appcast.xml` as `--previous` on the next release, or publish it first. The finished folder rules out `--never-listed` for that tag.

**If you lose your copy**, download the last published list yourself and pass the file unchanged with `--previous`. The command takes no list address, never looks one up and checks the file’s signature and release history before trusting it.

**If the command stops**, make sure the signing tool has stopped. A hard stop can leave the disk image mounted but hidden in Finder. Restarting the Mac closes it. A private `work-list-*` folder under `.build/releases` can hold signed files. Discard that run’s unfinished work after the image is closed. Only the final rename makes a complete folder. Check for it before retrying. An existing finished list stays intact.

**A listed release stays on the list.** An app that has seen a signed list refuses a later one whose newest release is older ([updates.md](updates.md) §4.4). Taking the newest release off would block checks until a newer one appeared. The command authenticates your previous list, preserves its entries byte for byte and adds one higher build.

**Last resort.** Do not delete a release from GitHub. Deleting a final recorded as a release or a gap makes the command refuse the last list whatever flags you pass. So does renaming the product or repository or changing the update key. Move the affected `list-TAG` folders out of `.build/releases` and keep them. With `--previous`, use an older copy that still passes and give `--never-listed TAG` for each public final between that copy and the new release. Otherwise use `--first` and name every earlier final still public that way. This marks even versions that were listed as never listed.

**No list is signed that names a higher build than the one that is published.** Somebody could keep such a list and show it later, and every app that saw it would then refuse the true one. So the list is signed after the release is out, and only for a release whose build number was read out of the app in its own disk image: not out of the tag, `facts.txt` or `project.yml`. A trial (§6.2) never goes on it, since its build number may never come out.

### 6.5 When something goes wrong

- **The script stops at step 0, since there is more than one valid certificate of the team.** It does not pick, since nobody could then say with which one a release was signed. Look at them in Keychain Access, under My Certificates, and decide which one signs releases. If anything still needs the other, export it with its key into a file with a password of its own. Then delete that one from the keychain. What was signed with it and has Apple's time stamp stays as good as it was. Do not withdraw it on Apple's page for this: that is for a key that somebody else may have, and stops apps that were signed with it.
- **The script stops at step 0, since there is no valid certificate, or none of the team.** Step 1 of §6.1 says what must be there, and step 4 where the team stands. Keychain Access shows whether the certificate has ended and whether its key is under it.
- **Apple has not answered within four hours.** It goes on looking, and the script has given up. Ask now and then, with your own profile's name if it is another:

  ```bash
  xcrun notarytool history --keychain-profile sight-notary
  ```

  When the submission reads "Accepted", start the script again. It builds and sends anew, since it takes over nothing from a run that did not finish.
- **Apple says no.** When the script says that Apple's reasons are in the log, they are in the work folder's `log.txt`, after `notarytool log`. Each names a file in the app.
- **The script says that Apple's reasons, or its notes, could not be fetched.** Ask by hand. NUMBER is the `id` in `log.txt` after `notarytool submit`:

  ```bash
  xcrun notarytool log NUMBER --keychain-profile sight-notary
  ```

  A release whose notes were not read is not published.
- **The script says that there are no credentials under the name.** The notary profile has another name, or lies in another keychain than the login keychain. `--notary-profile NAME` tells the script the name, and step 3 of §6.1 says how one is made.
- **The script says that something was not signed within four hours.** Most likely macOS asked whether `codesign` may use the key, and nobody answered. Start again, and be there (§6.2).
- **The Mac went off, or the script was killed.** The folder `unfinished-…` is not a release, whatever lies in it. Delete it.
- **The script says that `xcrun` did not finish in time,** in step 6 or 7. The network was slow, or macOS asked whether `notarytool` may use the credentials and nobody answered. Start again.
- **A release that is out turns out to be bad.** It is followed by a newer one, with a higher version and a higher build number. It stays on GitHub and on the list of versions (§6.4), and its tag does not go into `Config/tags-that-do-not-count.txt`: that file is for a tag that was pushed by mistake and from which nothing was published.

**What the disk image does not have yet:** a background, places for the two things in it, or an icon of its own (M6-17). It shows the app and the link as any folder would.
