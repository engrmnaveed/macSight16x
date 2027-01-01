# Build 16x Sight from source

This guide takes you from nothing to a running app, on your own Mac. It assumes that you have used the Terminal before, and nothing about this project. If you want to change the code, read [CONTRIBUTING.md](../CONTRIBUTING.md) after it.

You do not need an Apple developer account.

## 1. What you need

- A Mac with Apple silicon, and macOS 26 or later. Your version of Xcode may ask for a newer macOS.
- **Xcode 27 or later**, from Apple. If it is new on your Mac, open it once and let it finish what it asks for. The Command Line Tools alone are not enough.
- **XcodeGen**, which makes the Xcode project from a text file. With [Homebrew](https://brew.sh):

  ```bash
  brew install xcodegen
  ```

- An internet connection for the first build. It fetches two libraries from GitHub, [GRDB](https://github.com/groue/GRDB.swift) and [Sparkle](https://github.com/sparkle-project/Sparkle), each in one fixed version.

## 2. Get the code and build it

```bash
git clone https://github.com/engrmnaveed/macSight16x.git
cd macSight16x
Scripts/build-app
```

The build says little while it runs. When it is done, its last line is the path of the app:

```
…/macSight16x/.build/DerivedData/Build/Products/Debug/16x Sight.app
```

What it builds is in the folder `.build` inside the repository. A Release build without a developer team doesn't start, because macOS won't load the update library into it. Use the Debug build above. To measure a Release build, add `ENABLE_HARDENED_RUNTIME=NO`.

The app is signed for your own Mac only, so it is not one to hand on to others.

## 3. Run it with sample data

```bash
open ".build/DerivedData/Build/Products/Debug/16x Sight.app" --args --demo
```

**No window opens.** Sight lives in the menu bar: look for a small grid of cells.

- **Click it** for Glance, the panel with the vitals and the sample day's agents.
- **Right-click it** for a menu. Its first line reads "Demo mode: sample data and planned features". "Open 16x Sight" opens the window, with the sections Now, Activity, Agents, Network and System.

Everything you see is a made-up day. Demo mode stores nothing of it, only where the window was. It also shows parts that are planned for later versions, such as a connection that was stopped: no build can hold or stop one.

You can add one of these after `--demo`:

| Add | What you see |
|---|---|
| `--demo-sampled` | The same day as version 1.0 is to show it: addresses alone, with no names and no amounts |
| `--demo-no-battery` | A sample Mac with no battery |
| `--demo-hold` | The question about a held connection, planned for a later version. Nothing real is held |
| `--demo-first-run` | The window that version 1.0 is to open the first time it is started. Its two switches can't be used here |

**Quit Sight before you start it another way.** While it runs, `open` only brings the running copy forward, and what stands after `--args` is not read. To quit, right-click the grid and choose "Quit 16x Sight".

## 4. Run it on your own Mac

**This starts recording.** Without `--demo`, Sight looks at the connections of programs in your account every few seconds. It can miss short connections. It keeps a record on this Mac for 30 days after each connection ends. Totals and some information about agent sessions stay longer. Read [what Sight stores](../README.md#what-is-stored-today) before starting it.

```bash
open ".build/DerivedData/Build/Products/Debug/16x Sight.app"
```

Click the grid in the menu bar to see Glance. Right-click the grid and choose **Open 16x Sight**. Activity shows today's connections, Network shows addresses, and Agents shows sessions. Now shows recent activity and live vitals. The charts in System fill in as Sight runs.

In **Settings → Privacy and data**, check the list of browsers. Sight normally keeps when a listed browser connected without saving addresses or ports. A browser running in another agent's or bot's session counts as that agent's activity. Adding an app to the list clears the past destinations Sight can trace to it. Addresses can stay in the record if Sight misses a copy of the browser, for example because it couldn't read its signature. See [security and privacy](engineering/security-privacy.md) §4.

To clear the history, choose **Delete everything…** in that tab and confirm. Recording starts again. Your browser list and settings stay in place. Quit Sight to stop recording.

Sight stores the record under `~/Library/Application Support/com.16xbrains.sight`. Your settings and the window position are in `~/Library/Preferences/com.16xbrains.sight.plist`. It needs no special permission or administrator's password. A copy built from source has no address to ask for updates.

## 5. When a step fails

| What you see | What to do |
|---|---|
| `Missing: xcodegen` | `brew install xcodegen`, then build again |
| `xcodebuild cannot find Xcode` | The Command Line Tools are selected, and not Xcode. Put the path of your Xcode in front of the command: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer Scripts/build-app` |
| The build cannot fetch a package | It needs to reach GitHub. Check the connection, then build again |
| The app runs, and there is no grid in the menu bar | The menu bar may be full. macOS 27 hides items that do not fit. Quit another menu bar app and look again |
| Sample data where you expected your own, or the other way round | The copy from before was still running. Quit it and start again |

If it still fails, [open an issue](https://github.com/engrmnaveed/macSight16x/issues/new?template=bug_report.yml) with the step, the last lines of what was printed, and your versions of macOS and Xcode. Take out your user name and anything else that is private first. A step of this guide that did not work for you is a fault worth reporting, also if you found the way round it.

## 6. Remove it again

1. If you turned on opening at login, turn it off, in Sight's Settings under General.
2. Quit Sight.
3. Move the folder `macSight16x` to the Trash.
4. Move what it stored to the Trash. However you ran it, demo mode included, look for its settings file, `~/Library/Preferences/com.16xbrains.sight.plist`, which also holds where the window was. If you ran it on your own Mac's figures, what it recorded is in the folder `~/Library/Application Support/com.16xbrains.sight`. In Finder, "Go to Folder…" in the Go menu takes you there. macOS may have kept a few small files under the same name in other folders of your Library, and Xcode's tools keep copies of the two libraries in their own cache.

## 7. In Xcode

```bash
xcodegen generate
open Sight.xcodeproj
```

Choose the scheme **Sight** and run it. For demo mode, add `--demo` to the arguments in the scheme's Run settings. Never edit the project by hand: it is made from `project.yml`, and git ignores it. A build in Xcode does not record which commit it was made from. One by `Scripts/build-app` does, and "About 16x Sight" in the app menu shows it while the window is open.

## 8. Run the tests

One package, with nothing but Xcode:

```bash
swift test --package-path Packages/SightCore
```

The two checks that GitHub runs on every pull request:

```bash
brew install swiftformat swiftlint
Scripts/check
Scripts/check-license-headers
```

`Scripts/check` builds the app, and runs the lint, the project's own rules and every package's tests. The second command looks for the license line at the top of the Swift files and the scripts, and on GitHub it is a run of its own. The first takes long: about 40 minutes on GitHub's machine in December 2026. [CONTRIBUTING.md](../CONTRIBUTING.md#building-from-source) says what it does and where its logs are.

## 9. What works without an Apple developer account

| What | Without an account |
|---|---|
| Building and testing every package | Yes |
| Building the app and running it with sample data or with your own Mac's vitals and connections | Yes |
| Building the app the way a release is built, to compare with somebody else's build ([releasing.md](engineering/releasing.md)) | Yes, with exactly the version of Xcode that GitHub's builds use |
| The network filter, planned for version 1.1 | No. Running one needs a paid account. The app does not contain it, and building it for a team other than the maintainer's is not supported yet |
| Watching the use of permissions, planned for version 1.4 | No. It also needs an entitlement that Apple grants to a team on request |

**Never try a network filter on the Mac you work on.** A faulty one cuts off the network for every app. Use a spare Mac. Nothing in this guide builds or starts one.

## 10. How far this guide has been checked

| Step | What checks it |
|---|---|
| Fetching the code and the two libraries | GitHub does both on a new machine, for every pull request and for `main` ([ci.yml](../.github/workflows/ci.yml)). When several changes reach `main` in a row, one run can stand for all of them |
| Making the project and building the app | The same run, by `Scripts/check`, with the commands that `Scripts/build-app` uses, on macOS 27 with Xcode 27.3 and a fixed version of XcodeGen. It also checks that the app carries no team, no profile and no entitlement that Apple grants |
| The tests | The same run, for every package that the change can affect, and for all of them on `main` |
| `Scripts/build-app` itself | Its options, and what it asks of Xcode, are tested there with stand-ins. The two messages of its own in section 5 are not tested. No job runs it for real |
| Installing the tools with Homebrew | No job. GitHub's run fetches fixed versions instead, and Homebrew gives you the newest |
| Starting the app, and what you see then | No job. This is looked at by hand |
| Removing it (section 6) | No job. The places come from reading the code |
| Building and running it in Xcode's own window (section 7) | No job. GitHub's run makes the project with `xcodegen generate` and two more options, and never opens it in Xcode |
| The whole guide, by someone who has never seen the project | Not yet. If you are the first, please [tell us](https://github.com/engrmnaveed/macSight16x/issues) how it went |
