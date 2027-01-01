# App updates

How Sight replaces itself with a newer release (M6-02). It uses Sparkle 2, a library that many Mac apps update themselves with.

## 1. What is built so far

- The package `SightUpdates` holds the library, pinned to one release, and the app links it.
- The settings that hold the library are in the app's `Info.plist`, and a check keeps them as they are (§3). The address of the list of versions and the public half of the update key stand in their places (§3.1).
- The updater itself, behind the model that decides when it asks and what it does (§4, and [views.md](views.md) §19 for the model). Its tests run the library against a server on the same Mac.
- The joins in the app: the update window, the card in Settings, the lines in both menus and in Glance, and what a quit does ([views.md](views.md) §19.4 to §19.8).
- **No copy asks yet.** The address and the key are in their places since January 1, 2027, and only a release gets them (§3.1). No release has been made, so no copy that anyone runs has either: the app makes no request, reads no list of versions and offers no update, and Settings says that the copy was built from source. Nothing is published at the address yet: the list comes with the first final release ([releasing.md](releasing.md) §6.4). The switch on the last screen of the first run has its place ([views.md](views.md) §18); live mode doesn't open that window yet.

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
5. Repeat the cancellation trial in §4.4 with the new release. Check that cancelling a large download of the list still stops the transfer and frees its memory, several times in a row. Record the connection order separately.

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
| `SIGHT_UPDATE_FEED_YES`, `SIGHT_UPDATE_KEY_YES` | The two places: the address of the list of versions, and the public half of the update key. The maintainer gave both, together, on January 1, 2027. Neither stands there without the other |
| `SIGHT_UPDATE_FEED_`, `SIGHT_UPDATE_KEY_` | What a build without the switch reads instead of the two places. Always empty. They have to be set: a name that nothing sets can be given a value by an environment variable, or by a person's own `Config/Signing.local.xcconfig` |
| `SIGHT_UPDATE_FEED`, `SIGHT_UPDATE_KEY` | What a build gets: with the switch, what stands in the two places; without it, nothing |

`App/Info.plist` takes the last two as `SUFeedURL` and `SUPublicEDKey`. On December 24, 2026 this was tried with made-up values in both places: a plain build held neither, and a build with the switch held both.

**The command line decides, and one other thing with it.** Xcode lets the settings file that the environment variable `XCODE_XCCONFIG_FILE` names go before the project's settings, as it does the command line. Nothing in `project.yml` can shut that out. So whoever sets that variable to a file with the switch in it asks for a release's settings on purpose, and the script that makes a release hands it to no tool. `--built` (§3.3) finds an app that came of it. **Whatever else might set the switch, the finished app has the last word: the script that makes a release is to run `--release` on the very app that it publishes.**

The address stands in `project.yml` and nowhere else. It is written `https://<host name>/<number>/appcast.xml`; the number lets a later release ask for another list while older ones go on asking for theirs. Before it is set, and at each release, the person who releases checks that nobody else can come to answer there ([releasing.md](releasing.md) §6.4).

### 3.2 The library's settings

They are in `App/Info.plist`, the same in every build.

| Key | Value | Why |
|---|---|---|
| `SURequireSignedFeed` | yes | A list that the update key did not sign is not believed, but for the way back after a lost key (below) |
| `SUVerifyUpdateBeforeExtraction` | yes | A download is checked before it is unpacked. The library needs it for the line above |
| `SUAllowsAutomaticUpdates` | no | Nothing is downloaded or installed before the person asks for it |
| `SUEnableAutomaticChecks` | yes | The check is on until the person turns it off, and the library does not ask in a window of its own |
| `SUScheduledCheckInterval` | 86400 | Once a day |

- **The first three and the public key are read from the app itself**, and from no preference. What the library makes of the first one after 20 days does hang on a preference, and Sight has a lock of its own for that (below). The last two are what holds until the person chooses otherwise.
- **The address is not.** The library looks in the app's preferences first, where another program of the same person could write one. So the updater answers with the address in this file, and none is made where the file has none (§4.2).
- **In the app, two other files go before `Info.plist`.** The library asks for each setting with `objectForInfoDictionaryKey:`, and that call gives the text of a localized `InfoPlist.strings` first, or of the `InfoPlist.loctable` that Xcode may make of it. (`infoDictionary` gives the value in `Info.plist` whatever a strings file says, so a test that reads that one would see nothing wrong.) The library takes a text for a yes or no as well, so `"NO"` there would turn a lock off. And the system reads a whole `Info-macos.plist`, if there is one, in place of `Info.plist`. All of this but the library's own reading was tried on a made-up app on December 24, 2026; what the library does is read in its source at the pinned tag. So no strings file, in any language, may hold a name of the library's settings, nor a build number or a version, which the library reads the same way; and no such second file may exist (§3.3).
- **What happens after 20 days.** When a list fails its signature, the library notes the day. If every list since then has failed too, and 20 days (1,728,000 seconds) have passed, it reads the list all the same: without its words and links, and with no update marked as urgent. This is its way back for an app whose maintainer has lost the update key. What such a list offers must still be a newer version, and the download must still be signed with the update key or, failing that, with a Developer ID of the app's own team. `SUSignedFeedFailureExpirationInterval` could change the wait. It is left out on purpose, and the check refuses it.
- **Sight counts the 20 days itself too, and nothing in the preferences shortens them.** The library keeps its day in the app's preferences. Any program of the same person can write an early one there, and the library then reads the next unsigned list at the first try. So Sight looks at what the library found of each list's signature (`SUAppcast.signingValidationStatus`). It refuses a list that is not signed until 20 days have passed, in one run of Sight, since the first of them, with no signed list in between (`UnsignedLists`). It counts in memory, by a clock that goes on while the Mac sleeps and that does not move when the time is set.
- **What that costs.** After a lost key, the way back opens only where Sight has run for 20 days without being closed. Everywhere else the row in Settings goes on saying that the list was not signed, and the person gets the new version from the download page.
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

**It finds XcodeGen on its `PATH`.** The script that makes a release (M6-01) runs the check too. It gives it macOS's own folders and, after them, the folder of the one XcodeGen that it fetched itself by its SHA-256. If the check is ever to start another program that does not come with macOS or Xcode, that script has to hand it over as well. The script and its tests pass the switch, so they stand in the check's list of files that may name it (`mayNameTheSwitch`).

**A build of the project runs nothing of its own.** Xcode gives a script phase of a target, and an action before or after one of a scheme's, every setting in its environment, so a script there can take the address and the key without naming either and write them into the app. The project has none, and the check refuses one, whatever it says; a build rule, another build tool and a package's plugin too. It also refuses every other part of the generated project, the schemes among them, that names one of the seven settings. Instead of a script: a file goes into the app as a resource (`buildPhase: resources`) or by a phase that copies files, which the check allows; a file that has to be made is made by a script in `Scripts/` and committed, as the design tokens and the icon are; and what a finished app needs, the script that makes a release does after the build. If the project has to run something all the same, the check needs a rule for it first.

**No text of the project comes from the environment.** XcodeGen puts the value of an environment variable where `project.yml` says `${NAME}`, also where the name of a setting stands. The check, `Scripts/build-app` and `Scripts/check` ask it not to (`--no-env`), and the check refuses such a text, for whoever generates the project by hand.

**Every other file is searched by its bytes**, whatever its kind and encoding, for the names of the seven settings: each file that git keeps or would keep. Only the ones that the script lists may hold them, and documents (`.md`), from which no build takes a setting. A file that cannot be read, or a link out of the repository, is a failure and not a file left out.

**A key with one wrong letter** is mostly still a sound key, and no look at the key alone finds it. An app released with it could never be updated by the right one. So the maintainer signs `Config/Updates/key-check.txt` once with the update key, and the signature stands beside it as `key-check.signature`. The check refuses a key that did not make that signature.

**What it cannot tell** is whether the address and the key are the maintainer's. A change that fills or replaces both, with a signature that fits, passes. The maintainer has to see such a change before merging it; GitHub does not ask for that look today (§2.1). Nor does it see a script of the repository that puts the name of the switch together from parts, or one that writes an address and a key into a finished app and names no setting. `--built` finds an app that one of them made, if it is the app that is looked at.

### 3.4 Where the update key is kept

**Open for the owner to decide.** The update key is separate from the Developer ID certificate used to sign the app.

| Where | What it protects against | What it costs |
|---|---|---|
| Login keychain | The keychain protects the key while locked. Requiring approval for every read can guard against unapproved use while logged in (**Verify**). | No extra password to manage, but the keychain is usually unlocked throughout the session. The owner must remove automatic access and check each request. |
| Separate keychain file | Keeping it locked between releases blocks access even by programs running as the owner while they are logged in (**Verify**). | The owner manages another password, makes the file searchable and unlocks it for signing, then locks it and restores the search list even after interruption. Access still matters while it is open. |

The manual workflow [`try-update-keychain.yml`](../../.github/workflows/try-update-keychain.yml) tests the separate file with a disposable key on a GitHub runner. It changes the default keychain and search list during the trial. Run it only there, with the owner’s agreement.

In Sparkle 2.10.1 (`generate_keys/main.swift` and `sign_update/main.swift`), `generate_keys` stores the key as a generic password for service `https://sparkle-project.org` under the account given by `--account` (default `ed25519`) and sets no access list. Its `-p` prints the public key, `-f` imports a key and `-x FILE` writes the private key in plain text without asking for confirmation itself. `sign_update` can read the same item or take a key from a file or standard input.

**Verify** what macOS allows by default. It may let the program that created the item read it again without asking. If so, another program running as the owner could invoke that same `generate_keys` with `-x` to copy the private key silently while the keychain is unlocked. This has not been tried.

For either choice the owner creates the key once with the pinned `generate_keys --account ALIAS` and gives the same account name to `Scripts/make-version-list`. Only the public half goes in `project.yml` (§3.1). [Releasing §6.1](releasing.md#61-what-is-set-up-once) explains how to have SwiftPM check the tools in a new folder, sign the check text and keep a backup.

Immediately remove `generate_keys` from the item’s always-allowed apps and require confirmation for each use (**Verify**). Choose **Allow** for each expected request, never **Always Allow**, including for `sign_update`.

The writer checks the archive against the SHA-256 pinned in the tagged SightUpdates manifest and checks the unpacked files again at each use. It calls `sign_update --account ALIAS -p FILE` once for the disk image and once for the list. `FILE` holds the bytes to sign. The signer gets the key only from the keychain by account name, with no key file and empty standard input. Only the signer gets the owner’s home folder. The writer opens, locks and changes no keychain and never sees the private key or password.

## 4. How the app uses the library

Three parts, each of which knows only the next:

| Part | Where | What it does |
|---|---|---|
| `UpdateModel` | `SightPresentation/Updates/` | Decides: when Sight asks, what a press does, what is said. A value, with no library in it ([views.md](views.md) §19.1) |
| `AppUpdates` | the same | Hands the model what happens, one thing after the other, and has each step it gives carried out |
| `SparkleUpdater` | `SightUpdates` | The one that knows Sparkle, behind `UpdaterService` |

### 4.1 When it starts

**Sight makes no check by itself before the person has pressed "Done" on the last screen of the first run.** No clock, no start of the app and no opening of a window starts the updater before that. That screen has the switch "Check for updates automatically" and the sentence that says what a check sends. The switch is the one that Settings has, over one value: turned off in either place, it is off, and nothing starts by itself.

**A press of the person's own may start it earlier**: "Check now" in Settings, or a change of the switch there. The same sentence stands beside both. The first run counts somebody as told without it in one case alone: Sight already opens at login, and nothing was ever kept of a first run ([views.md](views.md) §18.1). After such a press, with the switch on as it is at first, the daily checks go on for as long as Sight runs, also if the first run is not left meanwhile: the person has seen the switch and the sentence. At the next start of Sight the rule above holds again.

It matters because **starting the library's updater for the first time checks at once**, and no setting of the library's holds that back. Making one does nothing. What holds the rule:

- the model gives `start` for those acts alone, and for a launch after the first run was done in an earlier run. Its tests go through every state;
- `AppUpdates` is the only code that passes `start` on, and one file makes the library's updater (`UpdateStartTests` reads the sources for it);
- in demo mode, in a test, in a copy built from source and on the disk image no updater is made at all;
- with the library itself: no request reaches the server before the first run is left, and one does after (`LoopbackTests`).

**A start can fail**, for example when the key built into the app is none. The library then does nothing at all. Sight writes one line to its log and says it as a check that failed, so the row reads "Couldn't check." and not "Not checked yet." It is not tried again before Sight is opened the next time: nothing about it changes while Sight runs. `Scripts/check-update-key.swift` is there so that no release comes to this.

### 4.2 What it takes from the preferences

The library reads its settings from the app's preferences before the app's own file, and any program of the same person can write there. Sight has one setting of its own among them, `SUEnableAutomaticChecks`. The app hands its preferences to `SparkleUpdater`, and no package takes the person's own.

| Another program writes | What Sight does |
|---|---|
| Another address (`SUFeedURL`) | It is never asked for: the updater answers with the address built into the app. The value is removed too |
| Another interval (`SUScheduledCheckInterval`), "send facts about the Mac" (`SUSendProfileInfo`), "download by itself" (`SUAutomaticallyUpdate`) | The right value takes its place before the updater is made, at each start and after each check. It always stands there, so what is written into the preferences of every app of the account, which can't be removed, never gets through. Were the facts asked for all the same, the updater names none that may be sent |
| A version to skip | Removed at the same moments. Sight never offers to skip a version. One in the preferences of every app is not covered: the daily check then passes that version over and Sight says that it is available, and "Check now" finds it |
| The switch as a text, "NO" or "0", as `defaults write` and an argument at the start leave it | It is read as the library reads it, so the switch says what the updater does |
| An early day as the first on which a list was not signed (`SUInitialFailedFeedSigningValidationDate_` and the app's identifier) | The library then hands on a list that is not signed. Sight refuses it, whatever day stands there (§3.2) |
| Another record of the last answer (`Updates.answer`, Sight's own) | What is written there is what Sight knows, until the next answer. For the newest release that a list has named, see "An old list" in §4.4 |

**The library keeps values of its own there**: when it last checked, the first day on which a list was not signed, and `SUUpdateGroupIdentifier`, a random number for this Mac. With it a new version could be given out to some Macs first. Sight's list never asks for that (§4.4), and the number is never sent. Removing Sight takes these away with the app's other settings. "Delete everything" deletes the record and leaves the settings, these among them (`../decisions.md` #196 d).

This keeps the sentence true against a stray value. It is no defense against a program that means harm and runs as the person: that one can replace the app.

### 4.3 What a request says

`UpdateRequest` and the updater's delegate hold it, and `LoopbackTests` compares every header of the request for the list, of a second request after it, and of the one for a new version:

| Header | Value |
|---|---|
| `User-Agent` | `16x Sight/1.0.0`: the app's name and version |
| `Accept-Language` | `en`, on every Mac. Without it the system would send the languages the Mac is set to |
| `Accept` | `application/rss+xml,*/*;q=0.1` for the list, `*/*` for a new version. The library's, the same for everybody |
| `Accept-Encoding`, `Connection`, `Host` | What macOS sends with any request |

No cookie is taken or sent, and no answer is kept. So the marks that a server gives with an answer (`Set-Cookie`, `ETag`, `Last-Modified`) do not come back with the next request. The library asks through the stores that macOS keeps for the whole app and has no setting for them, so Sight sets the stores themselves: they hold for every request the app makes, and nothing in Sight needs a cookie or a kept answer.

**A server can send Sight on to another one**, for the list and for a new version, and the library follows with the same headers; it has no setting against that. The download needs it, since GitHub hands a release's file on to another host of its own. It opens no way in: the list and the file must both still be signed, and macOS refuses an address with plain `http`. The next check asks the first address again.

**What the test cannot see** is the encrypted connection itself, since the server on the same Mac speaks plain HTTP. macOS can pick up an earlier connection with a ticket that the server gave it, and a server can recognize that ticket for as long as macOS keeps it.

### 4.4 What is taken from an answer

The library decides whether a list is signed and whether a release in it is newer, by the build number. Sight takes these from it and nothing else:

| The list says | Sight takes it |
|---|---|
| A version (`sparkle:shortVersionString`) and a build (`sparkle:version`) | Three numbers with points between them, and one whole number. A release that is named otherwise is not offered, and the check counts as one with no answer |
| What changed (`description`) | Only where the list says `sparkle:format="plain-text"`. Without that it is left out, so no markup is ever read or shown |
| A page to read in place of a download | It is not offered. That a newer version is out is said |
| Which macOS a release needs (`sparkle:minimumSystemVersion`, `sparkle:maximumSystemVersion`) | One to three numbers of at most three digits, with points between them (`UpdateMacOS`). Anything else is left out, and the line then names no version of macOS |

**"Nothing to offer" is not always "nothing newer".** The library says both with one error, also when a newer release is out that this copy can't take. For some of those it names the release and gives a reason (`SPUNoUpdateFoundReason`). **For others it says that the running version is the latest:** it leaves them out before it compares. Those are a release that needs a version in between first (`sparkle:minimumUpdateVersion`), and, in a check of its own, one that is given out over some days (`sparkle:phasedRolloutInterval`) and one that is written down to be skipped.

So Sight looks at the list itself. The library hands it the whole of each list that it has accepted (`updater(_:didFinishLoading:)`), and `ListedRelease.newest` takes the highest build that is newer than the running one, by the library's own comparison. `UpdateReport+Library` puts the two together, so that Sight never says "Up to date." or "No newer version was found." beside a newer release that the list names:

| The library's reason | The report | Words, with version 1.0.1 ([views.md](views.md) §19.3) |
|---|---|---|
| `OnLatestVersion`, `OnNewerThanLatestVersion`, and the list has nothing newer | `nothingNewer` | No newer version was found. |
| The same, and the list has something newer | `outOfReach`, `notSaid` | Version 1.0.1 is available, but Sight can't install it by itself. |
| `SystemIsTooOld` | `outOfReach`, `needsNewerMacOS` | Version 1.0.1 needs macOS 27 or later. |
| `SystemIsTooNew` | `outOfReach`, `needsOlderMacOS` | Version 1.0.1 needs macOS 26.4 or earlier. |
| `HardwareDoesNotSupportARM64` | `outOfReach`, `needsAppleSilicon` | Version 1.0.1 needs a Mac with Apple silicon. |
| `Unknown`, and any that a later release of the library adds | `outOfReach`, `notSaid` | Version 1.0.1 is available, but Sight can't install it by itself. |
| None, or a release that can't be named | `failed` | Couldn't check. |

`UpdateReportTests` holds each row, and `LoopbackTests` runs the library itself against a list with each of these elements, except the one about Apple silicon: no Mac that runs Sight lacks it, so that row is there to be true and not to be met. A version that is only held back from the daily check is found by "Check now", which stands beside the line.

Where one newer release can be taken and one that is newer still can't, the first is offered and the second is remembered. The next version of Sight then doesn't say "Up to date." from that record ([views.md](views.md) §19.1).

**A release on a channel (`sparkle:channel`) is not counted.** It is for people who joined that channel, and Sight has none to join.

**The highest build must match the published release exactly.** Before signing the new list, `Scripts/make-version-list` reads the build number from the app in the newest final’s published disk image. It refuses a list whose highest build is lower, which would leave that release out, or higher, which could make Sight refuse the true list later. It preserves every previous entry byte for byte in version order and adds just the new release. Build numbers must rise at every step.

Every earlier public final must appear exactly once, as a release or a recorded gap. If listing a published final failed, the person releasing can name that gap once with `--never-listed TAG`. The writer signs the gaps in the RSS channel’s `description` as `Never listed:` followed by the tags in version order, each preceded by one space. Sparkle ignores this text. Only new gaps after the previous list’s newest release may be added. An earlier omission, a repeated tag or a finished local list for a skipped tag stops the run.

The writer refuses `sparkle:minimumUpdateVersion`, `sparkle:phasedRolloutInterval`, `sparkle:channel` and `sparkle:informationalUpdate` as elements or attributes under any prefix. It accepts only its own whole-image format, with one enclosure per final. A candidate has no separate display version or opt-in channel, so it never goes on the list. [Releasing](releasing.md) §6.4 describes how to recover a lost list.

The writer verifies the trailing `sparkle-signatures` block against the unsigned byte count and the app’s public key before reading the XML. Immediately before signing it reads its own output back and compares the old entries and the one addition. After signing, `LoopbackTests.published` serves those exact bytes on the loopback interface to the app’s own updater, with the same public key. Sight must report a signed list naming the expected newest release. From the preceding build it must offer that release with the expected plain-text notes. For the first list, from its own build, it must find nothing newer. The test accepts no offer and installs nothing. The writer requires the digest of the bytes the test read.

**How long a check can take.** A check started by “Check now” or “Update…” has two minutes from the press to the answer, including time the Mac spends asleep. If the answer is still missing at the limit, Sight uses Sparkle’s cancellation for that check and says “Couldn't check.” The person can ask again at once. A late answer changes nothing. The time to consider an offer and the download of a new version are outside that limit.

**The daily check has no time limit of its own.** Sparkle schedules it once a day (86,400 seconds, §3.2) and gives Sight no way to cancel it. If the server keeps sending data often enough to avoid the system’s timeout and never finishes the answer, the check can stay open for as long as Sight runs. Sparkle holds the answer in memory, so its memory use can keep growing as more arrives.

While Sight is waiting for that answer, Settings shows “Checking…” and no failure. “Check now” stays enabled but starts no second check. If the row already offers a newer version, it keeps showing that offer instead. The update window says “Checking for a newer version…”. Closing the window or turning off automatic checks leaves the request running. If the answer never ends, quit Sight, open it again and press “Check now” to make a fresh check.

**Measured on the loopback with Sparkle 2.10.1, 1 January 2027.** With no response at all after the server accepted the connection, the system ended both kinds of check after about 60 seconds. With a response that sent one byte every 5 seconds or every 50 seconds, both kinds were still waiting after ten minutes before Sight added the limit. With the limit, the requested checks ended at two minutes. The daily checks were still waiting at ten minutes, when the observation ended.

**Cancellation and retry.** At the two-minute limit Sight says “Couldn't check.” at once. Only the next check waits. Sparkle reports the end of the check (`didFinishUpdateCycleFor`) but gives no event for the closing of the connection. Sight starts a fresh updater when that end arrives or, if it has not come, five seconds after cancellation, counting only time the Mac is awake. The same wait applies if an uninstall is called off after cancelling a person's check. A press while waiting is kept once, and its two minutes count from that press. A late or repeated end reaches only the old updater.

On 1 January 2027, over plain HTTP on the loopback with Sparkle 2.10.1, we pressed again in the call reporting failure for 1,000 checks and in the call reporting the end for another 1,000. The server saw no overlap in either run. The shortest gaps it measured from the old client hanging up to the next connection arriving were 3.400 ms and 3.355 ms respectively. Sparkle makes no promise about this order. Over HTTPS, macOS may keep a connection open and end just the transfer on it. That is our expectation for HTTPS, which this trial did not measure.

The test in `LoopbackTests.Time` cancels five unfinished 64 MiB answers in a row. Each time it checks that the server can no longer send bytes and the memory in use falls back near its starting level.

**What the host can do before the signature is checked.** Neither kind of check has a size limit. Whoever controls the host or can stand in for it can make Sight take a list of any size into memory, even within two minutes. A small compressed reply can expand into a very large list. The reply alone runs no code and installs nothing, and Sparkle checks the signature before parsing the list except for the way back after 20 days (§3.2).

*Sparkle 2.10.1, `SPUDownloader.m`, `SUAppcastDriver.m`, `SUAppcast.m` and `SUAppcastItem.m`, read 1 January 2027.*

**An old list is not believed.** Whoever controls the host of the list, or its name, can't sign a list, but could go on giving out an old one, which is signed. A security fix would then never arrive, and nothing would look wrong. A list carries no date that Sight could go by, but it has build numbers, and they only rise:

- **Sight keeps the newest release that a signed list has named**, in the record of the last answer (`UpdateAnswer.listed`). The updater says of every list what its newest release is, before it says what came of the check (`UpdateModel.Report.read`).
- **A list whose newest release is older than that one, or that names none, is refused.** The check counts as one with no answer ("Couldn't check."), nothing from the list is offered, and what Sight knew stays, a newer version above all.
- The releases that count are the ones above: not one on a channel or for another system, and not one that can't be named.
- A list that is read without a signature after 20 days (§3.2) is held to this too, and is not kept as the newest. Otherwise a single one with a very high build number would have every signed list after it refused.

**What this does not find.** On a Mac that never had the newer list, an old one is a list like any other, and Sight says that no newer version was found. Two lists with the same newest release are of the same age to Sight. And the record stands in the preferences: a program of the person's can take it away, or write a very high build number there. With such a number every list is refused and no update is offered; the update window then says "Couldn't check."

**So a release that is out is never taken off the list.** One that turns out bad is followed by a newer one. Every copy that has seen it would else refuse the list until a newer one is out. The script that will write the list has to keep to this. There is one address today; a release that asks another one (§3.1) has to settle what an older copy does that is put back after it, since that copy's own list may never name what the record holds.

An error of the library's is a fault by where the check or the update was when it came (`UpdateFault+Library`). The library's own words are never shown: they can hold an address, and were not written for this app. A list that was not signed, was signed with another key or was changed is told apart from one that did not come. Once no list has been signed for 20 days, one is read without its words (§3.2), which a test holds with a date in the past and a clock of its own.

### 4.5 When Sight is uninstalled or quits during an update

`AppUpdates.stopUpdates(within:)` says whether the uninstall can go on. Meanwhile no press begins anything. If Sight stays, `resumeUpdates()` lets it check again.

**A quit does the same**, and goes on whatever the answer is, after two seconds at most. It has to, since the library installs a version that is ready as the app quits, also one that the person has not answered. An update that is still being unpacked at the end of a quit is lost: the installer gives up when Sight is gone. The next check finds that version again. One that is being installed was waiting for the quit.

**A force quit or a crash gives Sight no time for that.** If a version that is ready waits for the person's answer then, the library may install it. The person agreed to that version earlier, since Sight fetches none before they do.

| Where the update is | What is done |
|---|---|
| Nothing or a version that is only offered | Sight leaves the offer and lets the updater go |
| Checking after a press | Sight cancels the check and lets the updater go |
| Daily check | Sparkle can go on receiving the answer until the transfer ends or Sight quits. Sight keeps this updater, refuses new checks and ignores any answer while stopped |
| Downloading | It is cancelled, and its end is waited for |
| Unpacking | The library has no way back here. Its end is waited for as long as the uninstall allows. If it becomes ready in that time, it is given up as in the next row. If not, the answer is no, and the update that the person agreed to goes on |
| Ready to install, also since an earlier run | It is given up. The library's word for that is "skip"; "dismiss" would install it when Sight quits, and Sight would be back |
| Being installed | It can't be ended. The answer is no, and nothing is changed |

Nothing of it is saved. The library writes down a version to skip when a release that was found ready is given up, and that is removed again before the end is told. The person's setting stays as it was.

**If the uninstall is called off** while a daily check is still running, Settings shows “Checking…” again and “Check now” waits for that same answer. If the check ended meanwhile, Sight starts a fresh updater.

**If a list arrives while an uninstall is open,** Sight itself keeps its refusal or what it read for that check. It shows nothing, writes no settings and leaves both the count of days without a signed list and the newest known version alone. If the uninstall is called off before the answer comes, Sight applies the same checks to that answer as if there had been no pause. If the check ends during the pause or the uninstall goes through, Sight keeps nothing from the list.

**Two rare limits.**

- If Sparkle never reports the end of a cancelled check and the Mac then sleeps for more than two minutes, a second press counts from the first. The person reads “Couldn't check.” without a new request, and the next press works.
- If an uninstall is called off within a few milliseconds of the daily answer, that answer is lost. The page says “Couldn't check.”, and “Check now” works.

### 4.6 What is tried, and what is not

`Packages/SightUpdates/Tests` runs the library with the app's own `Info.plist`, a key that is made in memory and a made-up app in a temporary folder, which holds that app's preferences as well. The server listens on `127.0.0.1` and at no other address.

**No test lets a download finish**, because the library then starts its installer. What comes after it (unpacking, installing, giving up what is ready) is tried with the calls that the library would make, and not with the library. So with the first signed build, on the test Mac: **Verify**

- that an update is installed and Sight opens again;
- that one that is given up when it is ready is not installed when Sight quits, and one that was found ready neither;
- that a quit while an offer of a ready version stands installs nothing, and one while it unpacks leaves the old version whole;
- that Sight quits for the installation while the licenses' sheet is open;
- that an uninstall during each stage leaves no Sight behind;
- that an account which may not replace the app is told so before anything is downloaded. `UpdatePlace` looks at the same things as the library, and the two are separate code: if the library finds an administrator is needed where `UpdatePlace` did not, macOS asks for a password.

**No test writes to the preferences of the program that runs the tests.** The library would: it notes there the first day on which a list was not signed. Each made-up app has such a day registered in memory, so the library finds one and writes none.

The tests leave two traces on a Mac, both made by macOS and both harmless:

- a folder and a file for the web requests of the program that runs Swift tests (`~/Library/HTTPStorages/swiftpm-testing-helper`), as for any test that makes one;
- the preference folders of the made-up apps in the temporary folder. A test deletes its own, and macOS writes the file once more a few seconds later. macOS clears that folder itself.
