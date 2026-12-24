# App updates

How Sight replaces itself with a newer release (M6-02). It uses Sparkle 2, a library that many Mac apps update themselves with.

## 1. What is built so far

- The package `SightUpdates` holds the library, pinned to one release, and the app links it.
- The settings that hold the library are in the app's `Info.plist`, and a check keeps them as they are (§3). The address of the list of versions and the update key have their places, which are empty.
- **Nothing makes or starts an updater yet.** The app makes no request, reads no list of versions and offers no update. The code that starts it and what a person sees of it come with the next parts of M6-02.

## 2. The library

| | |
|---|---|
| Library | Sparkle, `https://github.com/sparkle-project/Sparkle` |
| Version | 2.10.1, as a binary target in `Packages/SightUpdates/Package.swift` |
| Commit | `ab7d71291238df6e0492143b120c9b696a35f603` (tag `2.10.1`) |
| Released | October 25, 2026 (the GitHub release) |
| Archive | `Sparkle-for-Swift-Package-Manager.zip` of that release, 10,197,413 bytes |
| SHA-256 | `4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a`, computed from the file. It is the one in Sparkle's own `Package.swift` at the tag |
| License | MIT. Its license file also holds the notices of the code inside it: bsdiff (BSD), sais-lite (MIT), an Ed25519 implementation (zlib) and a signature verifier (BSD). All are in `NOTICE` |
| Its dependencies | None |
| Who links it | The app alone. `Scripts/check-imports.swift` lets only `SightUpdates` import `Sparkle`, only the app import `SightUpdates`, and only the app's target in `project.yml` link it. Code that runs as root (the network filter, any other system extension, the helper) may do neither, nor link `Sparkle.framework` by its name: a framework named so must be one of the macOS SDK's |

### 2.1 Why the archive is pinned here

SwiftPM can also take Sparkle as a package at an exact version, as `SightStore` takes GRDB. Then the digest of the archive stands in Sparkle's own manifest, at a tag. A tag can be moved, and the app is built by Xcode, whose record of what a tag pointed at is in the generated project, which is never committed. With the digest in our manifest, only these bytes build in a new build folder: SwiftPM compares it with the file it fetched, and with a copy from its cache too, and stops when they differ. This was tried with one character of the digest changed, on December 24, 2026: `swift package resolve` and Xcode's build of the app both refused the archive, whether or not the right one was already in the build folder.

**The digest is compared when the archive is unpacked, and never again.** A file that is changed later, in the unpacked copy inside a build folder, is built into the app with no complaint. So a release is to be built in a new, empty folder with a package cache of its own (M6-01).

**What holds the pin today.** `Scripts/check-imports.swift` holds the same address and digest, and refuses any other built code in any package. If the pin changes in one of the two places alone, the check fails, and with it the build that every pull request must pass. A pull request that changes both places passes, so the rest is the maintainer's own look before merging it. GitHub does not ask for that look: while there is one maintainer, no approving review is required (`../decisions.md` #16). Both files are in `.github/CODEOWNERS`, and so is `project.yml`, for the day reviews are required.

### 2.2 Which release

**The newest release of Sparkle 2 that has been out for two weeks or more, unless a newer one mends a published security fault that reaches the parts Sight uses.** Two weeks give others the time to find a release that is broken, or that its publisher did not make.

On December 24, 2026 that was 2.10.1, and Sparkle had published eight advisories. 2.10.1 already holds the mend for five of them:

| Fault | What it was | Mended in |
|---|---|---|
| GHSA-hg88-v3cw-3qrh (CVE-2026-47121) | A delta update could write outside the app through a link | 2.9.2 |
| GHSA-g3hp-f6mg-559v (CVE-2026-47122) | The installer took connections without checking who made them | 2.9.2 |
| GHSA-gmj2-gq3j-vqmj (CVE-2026-115568) | The mend of CVE-2026-47121 was not complete | 2.9.5 |
| GHSA-4v99-qgq9-6pxp (CVE-2026-137939) | Clearing a cache as root followed a link | 2.9.6 |
| GHSA-3x7w-j75x-ppq5 (CVE-2026-137938) | A file was checked at one path and moved from another | 2.9.6 |

The releases are the ones the advisories name. The archive's own change log names no advisory; its lines fit four of the five, and for GHSA-4v99-qgq9-6pxp it says only that a tool is no longer copied for root (2.9.6), so that row rests on the advisory alone.

The other three are mended only in newer releases, 2.11.0 (December 13) and 2.11.1 (December 23), so 2.10.1 has them. None reaches Sight:

| Fault | What it needs | Why it does not reach Sight |
|---|---|---|
| GHSA-gp69-q8j4-86h7, mended in 2.11.1 | A delta update signed with the app's own update key | Sight's releases hold no delta updates, and the key signs none |
| GHSA-rw5q-p75w-q253, mended in 2.11.0 | A sandboxed app that uses Sparkle's installer service | Sight is not sandboxed and does not use the service |
| GHSA-gcjm-h3jh-p2vc, mended in 2.11.0 | An installer package that was once signed with the app's update key | Sight is never published as an installer package |

2.11.0 also brings two settings that 2.10.1 does not know: `SURequireFeedBundleIdentifier`, which binds a list of versions to one app, and `SUAllowsPackageUpdates`, which refuses installer packages. A setting the library does not know does nothing, so neither may be counted on while 2.10.1 is pinned.

### 2.3 How the pin is moved

1. Read the release notes of every release in between, and [Sparkle's advisories](https://github.com/sparkle-project/Sparkle/security/advisories). Looking at the advisories is also a step of each release of Sight.
2. Compute the SHA-256 of the new archive from the file, and compare it with the one in Sparkle's `Package.swift` at the tag.
3. Change the address and the digest in `Packages/SightUpdates/Package.swift` and in `Scripts/check-imports.swift`, the version in `UpdateLibraryTests`, the version and any changed license text in `NOTICE`, and the tables of §2 and §2.2.
4. `UpdateLibraryTests` fails if the archive holds another release than the one named, or a program that is not in the table below. Look at what is new before you add it there.

With each new Xcode, repeat the trial of §2.1 with one character of the digest changed. Only that trial shows that SwiftPM and Xcode still refuse another archive; no check does.

### 2.4 What it adds to the app

All of it is in `Contents/Frameworks/Sparkle.framework`, about 3 MB. Nothing is installed anywhere else.

| Program | What it is for | Used by Sight |
|---|---|---|
| `Sparkle` | The library: asks for the list, reads it, downloads. It runs inside the app | Yes |
| `Autoupdate` | Checks a download once more, unpacks it and replaces the app | Yes |
| `Updater.app` | Shows progress if that is slow, and opens the app again | Yes |
| `Installer.xpc` | Starts the installer for a sandboxed app | No |
| `Downloader.xpc` | Downloads for a sandboxed app that has no network right | No |

The archive's programs are signed ad hoc, by no identity. A build made with no request to sign stays unsigned with them inside. `Scripts/check-unsigned-build` looks at every bundle and every program in the app, these five among them, and at both halves of a program built for two kinds of processor.

**One exception.** `Autoupdate` carries an entitlement of its publisher's, `com.apple.application-identifier`, with the value `org.sparkle-project.Sparkle.Autoupdate`. It names no team. The script allows that one, with that value, in that one program, and its answer says so. Any other entitlement there, or that one anywhere else, fails the check.

## 3. The settings that hold it

### 3.1 Which builds have an address and a key

**Only a release.** Every other build, one from source among them, has neither, so it has nothing to ask and nothing to check an update with. Xcode's *Release* configuration alone does not change that.

Seven settings in `project.yml` hold it:

| Setting | What it holds |
|---|---|
| `SIGHT_UPDATES` | The switch. Empty in the file. Only the script that makes a release passes `YES`, on the command line |
| `SIGHT_UPDATE_FEED_YES`, `SIGHT_UPDATE_KEY_YES` | The two places: the address of the list of versions, and the public half of the update key. Both are empty until the maintainer gives them, together |
| `SIGHT_UPDATE_FEED_`, `SIGHT_UPDATE_KEY_` | What a build without the switch reads instead of the two places. Always empty. They have to be set: a name that nothing sets can be given a value by an environment variable, or by a person's own `Config/Signing.local.xcconfig` |
| `SIGHT_UPDATE_FEED`, `SIGHT_UPDATE_KEY` | What a build gets: with the switch, what stands in the two places; without it, nothing |

`App/Info.plist` takes the last two as `SUFeedURL` and `SUPublicEDKey`. On December 24, 2026 this was tried with made-up values in both places: a plain build held neither, and a build with the switch held both.

**The command line decides, and one other thing with it.** Xcode lets the settings file that the environment variable `XCODE_XCCONFIG_FILE` names go before the project's settings, as it does the command line. Nothing in `project.yml` can shut that out. So whoever sets that variable to a file with the switch in it asks for a release's settings on purpose, and the script that makes a release is to unset it. `--built` (§3.3) finds an app that came of it. **Whatever else might set the switch, the finished app has the last word: the script that makes a release is to run `--release` on the very app that it publishes.**

The address stands in `project.yml` and nowhere else. It is written `https://<host name>/<number>/appcast.xml`; the number lets a later release ask for another list while older ones go on asking for theirs.

### 3.2 The library's settings

They are in `App/Info.plist`, the same in every build.

| Key | Value | Why |
|---|---|---|
| `SURequireSignedFeed` | yes | A list that the update key did not sign is not believed, for the first 20 days (below) |
| `SUVerifyUpdateBeforeExtraction` | yes | A download is checked before it is unpacked. The library needs it for the line above |
| `SUAllowsAutomaticUpdates` | no | Nothing is downloaded or installed before the person asks for it |
| `SUEnableAutomaticChecks` | yes | The check is on until the person turns it off, and the library does not ask in a window of its own |
| `SUScheduledCheckInterval` | 86400 | Once a day |

- **The first three and the public key are read from the app itself**, and from no preference. The last two are what holds until the person chooses otherwise.
- **The address is not.** The library looks in the app's preferences first, where another program of the same person could write one. The code that starts the updater must answer with the address in this file, and must make no updater where the file has none.
- **In the app, two other files go before `Info.plist`.** The library asks for each setting with `objectForInfoDictionaryKey:`, and that call gives the text of a localized `InfoPlist.strings` first, or of the `InfoPlist.loctable` that Xcode may make of it. (`infoDictionary` gives the value in `Info.plist` whatever a strings file says, so a test that reads that one would see nothing wrong.) The library takes a text for a yes or no as well, so `"NO"` there would turn a lock off. And the system reads a whole `Info-macos.plist`, if there is one, in place of `Info.plist`. All of this but the library's own reading was tried on a made-up app on December 24, 2026; what the library does is read in its source at the pinned tag. So no strings file, in any language, may hold a name of the library's settings, nor a build number or a version, which the library reads the same way; and no such second file may exist (§3.3).
- **What happens after 20 days.** When a list fails its signature, the library notes the day. If every list since then has failed too, and 20 days (1,728,000 seconds) have passed, it reads the list all the same: without its words and links, and with no update marked as urgent. This is its way back for an app whose maintainer has lost the update key. What such a list offers must still be a newer version, and the download must still be signed with the update key or, failing that, with a Developer ID of the app's own team. `SUSignedFeedFailureExpirationInterval` could change the wait. It is left out on purpose, and the check refuses it.
- **Two settings are owed.** `SURequireFeedBundleIdentifier` and `SUAllowsPackageUpdates` come with 2.11.0 (§2.2). The check refuses them while 2.10.1 is pinned, and asks for them once the pin moves.
- **One is left out on purpose.** `SUAllowsKeyRotationBeforeExtraction` would close the way back from a lost update key: a new key, brought by an update that is signed with the same Developer ID and notarized.

### 3.3 The check

`swift Scripts/check-update-key.swift` runs in `Scripts/check`. Its first lines say what it holds, rule by rule. It first tries itself on made-up repositories, projects and apps with deliberate mistakes.

| Run as | What it looks at |
|---|---|
| with nothing | The repository: the seven settings and the two places, `App/Info.plist`, every strings file, and every other file |
| `--built APP` | A built app that is no release: it must have no address and no key. `Scripts/check` asks this of the app it has just built |
| `--release APP` | A release: it must have the address and the key in `project.yml`, and no other setting of the library than the ones above. It looks at the repository too, as with nothing |

**It asks what a build gets, and does not trust what a file seems to say.** A setting can reach a build in more ways than a search for its name would find: a file that `project.yml` includes, a template, a target's own settings file, a name written with an escaped letter. So the check has XcodeGen generate the project in a temporary folder, looks at every configuration of the project and of each target there, and then asks Xcode for the settings it reads. For that it sets each of the seven in the environment, the switch turned on, and gives both places a made-up value. Without the switch on the command line, no target may get either. It builds nothing, and fetches no package.

**It finds XcodeGen on its `PATH`.** The script that makes a release (M6-01) runs the check too. It gives it macOS's own folders and, after them, the folder of the one XcodeGen that it fetched itself by its SHA-256. If the check is ever to start another program that does not come with macOS or Xcode, that script has to hand it over as well. The script and its tests pass the switch, so they are to stand in the check's list of files that may name it (`mayNameTheSwitch`).

**A build of the project runs nothing of its own.** Xcode gives a script phase of a target, and an action before or after one of a scheme's, every setting in its environment, so a script there can take the address and the key without naming either and write them into the app. The project has none, and the check refuses one, whatever it says; a build rule, another build tool and a package's plugin too. It also refuses every other part of the generated project, the schemes among them, that names one of the seven settings. Instead of a script: a file goes into the app as a resource (`buildPhase: resources`) or by a phase that copies files, which the check allows; a file that has to be made is made by a script in `Scripts/` and committed, as the design tokens and the icon are; and what a finished app needs, the script that makes a release does after the build. If the project has to run something all the same, the check needs a rule for it first.

**No text of the project comes from the environment.** XcodeGen puts the value of an environment variable where `project.yml` says `${NAME}`, also where the name of a setting stands. The check, `Scripts/build-app` and `Scripts/check` ask it not to (`--no-env`), and the check refuses such a text, for whoever generates the project by hand.

**Every other file is searched by its bytes**, whatever its kind and encoding, for the names of the seven settings: each file that git keeps or would keep. Only the ones that the script lists may hold them, and documents (`.md`), from which no build takes a setting. A file that cannot be read, or a link out of the repository, is a failure and not a file left out.

**A key with one wrong letter** is mostly still a sound key, and no look at the key alone finds it. An app released with it could never be updated by the right one. So the maintainer signs `Config/Updates/key-check.txt` once with the update key, and the signature stands beside it as `key-check.signature`. The check refuses a key that did not make that signature.

**What it cannot tell** is whether the address and the key are the maintainer's. A change that fills or replaces both, with a signature that fits, passes. The maintainer has to see such a change before merging it; GitHub does not ask for that look today (§2.1). Nor does it see a script of the repository that puts the name of the switch together from parts, or one that writes an address and a key into a finished app and names no setting. `--built` finds an app that one of them made, if it is the app that is looked at.

### 3.4 A trial of how the key is kept

The private half of the update key is to stand in a keychain file of its own, with a password of its own, and locked but for the moment a release is signed. Sparkle's tools have no option that names a keychain, so whether they can make a key there and use it hangs on how macOS behaves. **Verify.**

`.github/workflows/try-update-keychain.yml` finds out, on one of GitHub's machines, with a key that is made in the run and is good for nothing. A maintainer starts it by hand. It runs on no pull request and on no push, has no secret, and its token can only read. `Scripts/try-update-keychain` asks the questions and prints each with a yes or a no: whether the key lands in that file and in no other, whether a copy of the file opens elsewhere with the same key, whether a signature made with it fits, and whether the key is of no use while the file is locked or before somebody allows it. The script starts nothing on any other machine, because it changes which keychain is the default one. It knows GitHub's machine by two variables and by the account's home as the system gives it, which no variable can change; its first lines say what it would change on a person's Mac.

It has not been run yet. Its answers are written here once it has, and it is run again when the pin moves.
