# Spike S5 — menu bar meter

Ticket M0-05. Question from [`roadmap.md`](../../planning/roadmap.md) §3: is the 16-cell meter legible at true size in a macOS 27 menu bar (light, dark and tinted bars, and when items overflow), and what does a one-second redraw cost?

Measured on 4 December 2026 on one Mac: macOS 27.2.1, Apple silicon, two Retina displays at 2×, the menu bar in its light appearance, in ordinary development use with other work running. The prototype is [`Scripts/spikes/s5-meter`](../../../Scripts/spikes/s5-meter). Figures are from one machine on one day: treat them as sizes, not constants. **Verify** marks what was not tested here.

**Every image in this report is a render, not a screenshot.** The prototype draws the meter offscreen with the same Core Graphics code its live status item uses, over flat stand-in backgrounds. The real menu bar adds vibrancy and its own tint, which a render cannot show. The renders stand in for screenshots of the real bar until the owner takes them (§7).

## 1. The answer

**At 2× the meter reads as designed. At 1× it does not, because of a half-point inset, and three details need a decision from design. Updating the status item costs far more than drawing the meter: about 30 million instructions per update, 3.5 to 9 ms of CPU, almost all of it inside AppKit. The meter must redraw only when its picture changes.**

1. **The 0.5 pt inset blurs every cell at 1×.** Token `size-bar-glyph` centers the 15 pt grid in 16 pt with a 0.5 pt inset. At 2× that is one whole device pixel and the cells are sharp. At 1× every cell edge falls on a half pixel, so each 3 px cell smears over 4 px and the grid turns into a grey checkerboard (§3.2). Snapping the inset to the device pixel grid (0 at 1×, 0.5 at 2×) fixes it and changes nothing at 2×. 1× matters: many external displays still run at 1×.
2. **Held reads as four lit cells.** The pause is two bars exactly one cell column wide, with the 1 pt cell gap between them. Drawn in one color that is the same picture as the four bottom-right cells lit, with the gap between rows 3 and 4 filled in. In a template image, and on any bar where its color is lost, Held and "network and agents high" differ by one row of pixels. Two 2 pt bars with a 3 pt gap stay inside the same 7 pt box and on the pixel grid, and read as a pause (§3.3).
3. **Color in the bar is not reliable, so the shape has to carry everything.** On the light and dark stand-ins the signal colors have 4.1:1 to 6.7:1 contrast against the bar. On the design's own tinted stand-in the ring and octagon fall to 2.6:1 and 2.5:1, under the 3:1 that graphics need, and on a mid-blue bar the ring falls to 2.2:1 and nearly disappears. White template cells keep 4.0:1 or more on all of them. The app cannot adapt: AppKit tells it only whether the bar is light or dark, never what color is behind it, and a tinted bar is a dark one to AppKit. A template image keeps the signal visible on every bar; a colored signal can only be as visible as the wallpaper allows.
4. **Paused cells look lit at 1×.** A hollow 3 px cell with a 1 pt border has a one-pixel hole at 1×, so the paused agents row reads as four lit cells. At 2× the hole is 2 × 2 pixels and the row reads, barely.
5. **The octagon reads as a filled disc** at true size, at both scales. That is acceptable: Stopped is told apart from Review waiting by solid against hollow, and from Held by one shape against two bars.
6. **Cost.** Every update of the status item costs about the same, whatever the picture and even when it is the same image object again. Once a second that is 0.34% to 0.89% of one core, between a third and nearly all of the 1% NFR-1 allows the whole app at that rate; once every five seconds, 0.09% to 0.17%. A timer that finds nothing changed and leaves the item alone costs 0.01% to 0.02%. The colored style costs the same as the template, the hybrid about 1.2 times, value text 1.4 times, and a 200 ms cross-fade about 6 times. Only the stable figure, instructions, is exact; CPU time and energy move by 2 to 3 times depending on which kind of core runs the work (§5).

Recommendation, in full in §6 and §9: **keep the plan, with four changes.** Snap the inset per scale; draw the menu bar meter as one template image, signal included, and keep color for Glance; cut instead of cross-fading in the bar; and redraw only when the quantized picture changes, which `architecture.md` §7 already says. The design changes in §8 are for design to decide, ideally after the owner's screenshots.

## 2. How it was measured

Build the prototype, then run one command per measurement. Nothing here needs `sudo`, a permission or a setting change.

```
cd Scripts/spikes/s5-meter
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s5-meter"
```

| Section | Command |
|---|---|
| 3 Renders and contrast table | `"$BIN" render --out ../../../docs/engineering/spikes/S5-meter` |
| 5 Cost | `./run-cost.sh 60`, then `./run-cost.sh 40` (16 runs each, one after another; about 17 and 12 minutes) |
| 5 Where the time goes | `"$BIN" live --interval 1 --seconds 30 --vary --state held & sleep 5; sample $! 20 1` (the `sample` tool that ships with macOS, on the prototype's own process) |
| 4 Bar thickness, appearance, visibility | Printed at the end of every live run; `"$BIN" live --all --seconds 12` for ten items at once |
| 7 Screenshots | `"$BIN" live --all --seconds 100` and its variants in §7 |

Each live run shows one ordinary status item, waits 3 s for launch to settle, measures for the given time and quits by itself. CPU time is `getrusage` for the process; wakeups and energy are `proc_pid_rusage` (`rusage_info_v6`), for the process only. A redraw makes a new `NSImage` with a drawing handler and assigns it to the status item's button. `--vary` changes the fake levels on every redraw, so the picture really changes. Every cost run shows the Held state, so the colored and hybrid styles have a signal to color.

`run-cost.sh` also reads the total CPU time of WindowServer and ControlCenter with `ps` before and after each run. Those processes serve every app on screen and `ps` counts in 10 ms steps, so their change is reported only as a check that nothing large moves there.

## 3. Renders

Drawn by `render`: every A1 state left to right (calm, busy, review waiting, held, stopped, paused, recording, protection off), then the calm meter with value text `23%` and `↓4.2` in `stat-bar`. Layout follows the A1 frame: 14 pt side padding, 14 pt between items, 16 pt meter centered in a 24 pt bar. In each image the **top strip is the template image** (one color, as the menu bar would tint it) and the **bottom strip is the colored image** (signal in `notice`, `warn`, `danger`). The hybrid style draws the same picture as the colored one.

Template ink is the label color of the bar's appearance as AppKit resolves it: black at 85% on light bars, white at 85% on dark and tinted ones. Unlit cells are that ink at 22% (`cell-off`). Backgrounds are flat: the stop of each A1 wallpaper stand-in (`.wall` in the handoff CSS, not tokens) where the signal colors have least contrast, plus one blue stress case that is not from the design.

### 3.1 True size

The 2× files are shown at point size, so on a Retina screen they appear at true size.

| Bar | 1× (render) | 2× (render) |
|---|---|---|
| Light, `#C6DCD9` | ![Render: every meter state on a light bar at 1×, template above, colored below](S5-meter/bar-light.png) | <img src="S5-meter/bar-light@2x.png" width="385" alt="Render: every meter state on a light bar at 2×, template above, colored below"> |
| Dark, `#263F41` | ![Render: every meter state on a dark bar at 1×](S5-meter/bar-dark.png) | <img src="S5-meter/bar-dark@2x.png" width="385" alt="Render: every meter state on a dark bar at 2×"> |
| Tinted, `#855A7B` | ![Render: every meter state on a tinted bar at 1×](S5-meter/bar-tinted.png) | <img src="S5-meter/bar-tinted@2x.png" width="385" alt="Render: every meter state on a tinted bar at 2×"> |
| Blue stress case, `#3B6FC8` | ![Render: every meter state on a blue bar at 1×](S5-meter/bar-tinted-blue.png) | <img src="S5-meter/bar-tinted-blue@2x.png" width="385" alt="Render: every meter state on a blue bar at 2×"> |

### 3.2 Enlarged pixels

The same drawing, meters only, with each device pixel enlarged to a square block: 1× by 6 and 2× by 3, so both rows show one point at the same size. Rows top to bottom: template 1×, template 2×, colored 1×, colored 2×. The 1× rows show the half-pixel blur of finding 1.

| Bar | Render, enlarged |
|---|---|
| Light | ![Render, enlarged: every state on a light bar, template and colored, at 1× and 2×](S5-meter/pixels-light.png) |
| Dark | ![Render, enlarged: every state on a dark bar](S5-meter/pixels-dark.png) |
| Tinted | ![Render, enlarged: every state on a tinted bar](S5-meter/pixels-tinted.png) |

### 3.3 Proposed alternatives

Held, paused, recording, stopped and review waiting, template image only. At 1× the rows are: as specified, the inset snapped to the pixel grid only, and all three proposals (snapped inset, pause of two 2 pt bars with a 3 pt gap, paused cells as 1 pt dashes). At 2× snapping changes nothing, so the rows are: as specified, then the pause and dash proposals.

| Bar | 1× (render) | 2× (render) | Enlarged (render) |
|---|---|---|---|
| Light | ![Render: specified, snapped and proposed at 1× on a light bar](S5-meter/proposed-light.png) | <img src="S5-meter/proposed-light@2x.png" width="170" alt="Render: specified and proposed at 2× on a light bar"> | ![Render, enlarged: specified, snapped and proposed on a light bar](S5-meter/proposed-pixels-light.png) |
| Dark | ![Render: specified, snapped and proposed at 1× on a dark bar](S5-meter/proposed-dark.png) | <img src="S5-meter/proposed-dark@2x.png" width="170" alt="Render: specified and proposed at 2× on a dark bar"> | ![Render, enlarged: specified, snapped and proposed on a dark bar](S5-meter/proposed-pixels-dark.png) |

### 3.4 Contrast

Printed by `render`. WCAG contrast of each mark against the bar, at the worst point of each stand-in's full gradient. Graphics need 3:1 (WCAG 1.4.11). The colored signal uses the light token values on the light bar and the dark values on the others; the template ink is composited at its 85% alpha.

| Bar | Template cells | Ring (`notice`) | Pause (`warn`) | Octagon (`danger`) | Pause against template cells |
|---|---|---|---|---|---|
| Light bar | 11.2:1 | 4.1:1 | 4.3:1 | 4.6:1 | 2.6:1 |
| Dark bar | 8.6:1 | 5.1:1 | 6.7:1 | 4.9:1 | 1.2:1 |
| Tinted bar | 4.6:1 | 2.6:1 | 3.3:1 | 2.5:1 | 1.4:1 |
| Blue bar (stress case) | 4.0:1 | 2.2:1 | 2.9:1 | 2.1:1 | 1.4:1 |

The last column is how far the pause's color stands out from the cells beside it. On dark and tinted bars, yellow `warn` next to white cells is 1.2:1 to 1.4:1: Held is told from the cells by hue alone, which is the case the design system rules out.

## 4. Legibility findings

From the renders; the real bar is **Verify** until §7 is done.

| State | 2× | 1× as specified | 1× with the inset snapped | Notes |
|---|---|---|---|---|
| Calm | Reads | Grey checkerboard; rows hard to count | Reads | |
| Busy | Reads | Same blur | Reads | |
| Review waiting | Ring reads | Ring reads, soft | Ring reads; the 1.5 pt stroke leaves some grey pixels | Colored ring is 2.6:1 on the tinted bar, 2.2:1 on blue |
| Held | Two bars read, but as four lit cells joined | Same, blurred | Two 3 px bars with a 1 px gap: a block with a seam | Proposal: 2 pt bars, 3 pt gap |
| Stopped | Filled disc; the corners barely show | Filled disc | Filled disc | Distinct by being solid. Colored octagon is 2.5:1 on the tinted bar |
| Paused | Hollow cells read, barely | Blurred to grey | Four cells with a one-pixel hole: read as lit | Proposal for design: a different mark for paused cells (dashes shown) |
| Recording | Dot reads | Dot is a 5 px smudge | Dot reads; it sits half a point high, since a 4 pt dot cannot center on a 15 pt grid at 1× | |
| Protection off | Slash reads | Slash reads | Slash reads | Dimmed cells at 12% and 42% read as off |
| Value text | Reads | Reads | Reads | Must keep a fixed width (§6) |

Two findings about the platform:

- `NSStatusBar.system.thickness` returns **22 pt** on this Mac. The design draws a 24 pt bar. The meter is 16 pt either way and stays centered on whole points in both (3 pt or 4 pt above it).
- The status item's button drew in the **vibrant light** appearance (`NSAppearanceNameVibrantLight`), and the image's drawing handler was called for both that appearance and plain light. A template image is the form the bar is built to tint; a colored image depends on the app resolving the right appearance.

## 5. Cost

`run-cost.sh` ran twice: 60 s per run, then 40 s per run with instructions added to the output. Ranges cover both passes, plus repeats within them. Every run shows the Held state; `--vary` makes each update a different picture.

| Run | Updates | Instructions per update | CPU per update | Share of one core | Wakeups per second | Energy billed |
|---|---|---|---|---|---|---|
| Baseline: item shown, never updated | none | — | — | 0.001–0.005% | 0.12–0.18 | 0.01–0.03 mW |
| Template image, every 1 s | 1 per s | 30 M | 3.5–8.9 ms | 0.34–0.87% | 5.5–6.5 | 4.1–13.7 mW |
| Template image, every 5 s | 1 per 5 s | 30 M | 4.9–9.3 ms | 0.09–0.17% | 1.22–1.35 | 0.7–2.0 mW |
| Colored image, every 1 s | 1 per s | 28 M | 7.6–7.9 ms | 0.75–0.77% | 6.4–6.9 | 4.0–4.1 mW |
| Colored image, every 5 s | 1 per 5 s | 28 M | 6.9–7.1 ms | 0.12–0.13% | 1.22–1.42 | 0.9–1.1 mW |
| Hybrid (template cells, colored signal), every 1 s | 1 per s | 36 M | 8.7–9.1 ms | 0.86–0.89% | 6.0–6.6 | 5.1–6.2 mW |
| Hybrid, every 5 s | 1 per 5 s | 36 M | 6.6–9.0 ms | 0.12–0.16% | 1.15–1.32 | 1.4–1.9 mW |
| Template, 1 s, same picture as a new image | 1 per s | 30 M | 4.2–7.4 ms | 0.41–0.72% | 5.8–8.4 | 5.0–12.6 mW |
| Template, 1 s, the same image object assigned again | 1 per s | 29 M | 4.9–7.7 ms | 0.48–0.75% | 6.7–7.8 | 4.3–11.2 mW |
| Template, 1 s timer, item left alone when unchanged | none | 0.17 M per tick | — | 0.011–0.017% | 1.08–1.13 | 0.03–0.07 mW |
| Template, 1 s, 200 ms cross-fade (6 frames per change) | 7 per s | 170 M per change | 33–44 ms per change | 3.2–4.3% | 19.9–20.7 | 22–39 mW |
| Template, 1 s, value text as the button title | 1 per s | 41 M | 8.9–12.2 ms | 0.88–1.19% | 8.9–9.2 | 5.6–9.4 mW |
| Template, 1 s, accessibility label set on every update | 1 per s | 30 M | 9.1 ms | 0.89% | 6.7 | 4.0 mW |

How to read it:

- **Instructions are the stable figure.** The same run took 3.5 ms per update once and 8.9 ms another time, with energy moving the other way (13.7 mW against 4.1 mW). The likely reason is that the system ran this light work on a performance core in one run and an efficiency core in the other; the probe does not record which. Instruction counts agreed within 2% across runs. The last row was measured in the second pass only; in the first pass that run used a build without the option and counts as a plain template run.
- **About 30 million instructions per update, whatever the picture.** Assigning the very same image object again costs as much as a new one, so AppKit does the whole update every time it is touched. Only leaving the item alone saves it.
- **One update a second takes 0.34% to 0.89% of a core.** NFR-1 allows the whole app under 1% at a one-second rate, so a meter that updates every second would use a third to nearly all of that before any sampling. S7 measured a full connection pass at 0.67% per second; touching the status item once a second costs about the same.
- **Colored costs the same as template; hybrid about 1.2 times; value text 1.4 times; a cross-fade about 6 times.** Each frame of a fade is a full update.
- **Each update wakes the process about five times.** One update a second gave 5.5 to 6.9 wakeups per second against 1.1 for the timer alone.
- **Our own drawing is a small part.** The time spent in the prototype's own code before AppKit takes over was 0.2 to 0.9 ms per update (1.2 ms with value text), and the image's drawing handler a few percent of the samples below.

**Where the time goes.** A stack sample of a one-second template run (`sample`, 20 s at 1 ms) puts about 45% of the main thread's busy time in AppKit redrawing *replicant* snapshots of the status item (`-[NSStatusItem _updateReplicants]`, which renders the button into a bitmap with `cacheDisplayInRect`), about 40% in Core Animation commits that pass the item's new state to the system (`-[NSStatusItemScene updateSettings:transition:]`), and about 10% in `setImage:` itself. These are private names seen in a sample, recorded to explain the cost, not interfaces to use. They suggest that on macOS 27 the system shows a status item as a snapshot in each display's menu bar, which fits the observation that `CGWindowListCopyWindowInfo` returns no menu bar item windows on macOS 27. With two displays attached, the image's drawing handler ran three times per update. Whether the cost falls with one display: **Verify**.

**System side.** WindowServer's CPU over each run ranged from 8% to 28% of a core with other work on screen, and no change could be attributed to the meter; ControlCenter stayed between 0.10% and 0.35%. The cost of an update outside the app's own process is not measured here: **Verify** with Instruments on a quiet machine if it matters.

## 6. Recommended redraw policy

The cost is per update of the status item, whatever the picture, so the policy is about touching the item as rarely as the meaning allows.

1. **Sample at the vitals rate, redraw on change.** Keep the samplers on the architecture's schedule (one second while the meter is live, five otherwise). After each sample, compute the meter's picture key: the five-level value of each row, the signal, paused, recording and protection off. If the key equals the last one drawn, do nothing: do not assign an image, a title or an accessibility value. This is what `architecture.md` §7 already says; the measurement shows it must include "not even the same image object".
2. **Damp the edges.** A row that sits on a level boundary would flip every second. Change a row's level only when the value has crossed the boundary by a margin (for example 3 points of CPU) or stayed across it for two samples. How often the key changes in real use was not measured here, because this spike has fake data; **Verify** with the real samplers in M1, and record changes per minute on an ordinary day.
3. **One image per picture, made once.** Keep a small cache of images by key, bounded to a few dozen (there are some thousands of possible pictures, but an ordinary day uses few). It saves only the drawing, which is cheap, but it makes "is this the same picture" a dictionary lookup.
4. **No animation frames in the bar.** No cross-fade: cut to the new picture. The single Held pulse is allowed; the 10-second Stopped octagon is one change in and one change out.
5. **Value text off by default**, as the design already has it. When the person turns it on, it changes the item on most seconds, so it costs about what a one-second redraw costs; say so in Settings next to the option, in plain words, if it stays there. Keep its width fixed (figure spaces for missing digits, tabular figures), so the menu bar does not lay out every item to its left again when `9%` becomes `10%`.
6. **Accessibility value on change only**, together with the picture.
7. **Stop when nobody can see it.** When the item is hidden by the system (overflow, or turned off in System Settings › Menu Bar), do not redraw. Whether `occlusionState` reports this for status items on macOS 27 was not tested here: **Verify**. In the showcase run all ten items were reported visible, and they were on screen.

With this policy the meter's cost is the cost of one update times the number of real changes, plus a timer that is almost free (0.011% of a core at one second with nothing to draw).

## 7. Screenshots of the real bar: steps for the owner

The renders stand in for these. The prototype must not capture the screen (no `screencapture`, no Screen Recording), so this is a step for a person. It takes about 20 minutes. Change appearance or wallpaper only as described, and set them back afterwards.

**Build once:**

```
cd Scripts/spikes/s5-meter
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s5-meter"
```

**Each capture** shows every A1 state as its own status item, side by side, for 100 seconds, then quits by itself:

```
"$BIN" live --all --seconds 100                       # template image
"$BIN" live --all --seconds 100 --style hybrid        # template cells, colored signal
"$BIN" live --all --seconds 100 --proposed            # the proposals in §3.3
```

The terminal prints the order of the items and, at the end, how many were visible. If fewer than ten were visible, quit some other menu bar apps and run it again; that count is also the overflow check.

**What to capture:** while the items are showing, press Shift-Command-4, then drag a rectangle that covers all ten items and about 20 pt of the bar on each side. Do not include other apps' items if you can avoid it. macOS saves the file to the Desktop.

**The matrix**, one capture per cell, three runs per bar:

| Bar | How to get it | Files |
|---|---|---|
| Light | A light wallpaper (System Settings › Wallpaper, a light solid color) with Appearance set to Light | `real-light-2x-template.png`, `real-light-2x-hybrid.png`, `real-light-2x-proposed.png` |
| Dark | Appearance set to Dark, with a dark wallpaper | `real-dark-2x-…` (same three) |
| Tinted | A saturated mid-tone wallpaper, for example a teal or purple solid color | `real-tinted-2x-…` (same three) |
| 1× | Repeat the three bars on a display that runs at 1×, if one is available | `real-<bar>-1x-template.png` |

**Where to save:** rename each file as in the table and move it to `docs/engineering/spikes/S5-meter/`. Before committing, open each one and check that no other app's menu bar item, no name and no notification is in it; crop if needed. Then add a "Real bar" column to §3.1 that links them.

**Also note**, in a line under the table: whether "Reduce transparency" or "Show menu bar background" was on, and whether the colored signals in the hybrid captures are easier or harder to see than the template ones.

## 8. What this asks of design

In order of weight. Each is a question for design, with this report's suggestion; the owner's screenshots (§7) should be in hand before deciding 2 to 4.

1. **Snap the inset to the pixel grid** (finding 1). Suggestion: the grid starts on a whole device pixel at every scale, so 0 pt at 1× and 0.5 pt at 2×. Nothing changes at 2×. This is a rule for the build more than a design change, but the token text says "0.5px inset", so it needs design's agreement.
2. **Color in the bar** (finding 3). Either (a) the menu bar meter is one template image and the signal is a shape in the bar's own color, with color kept for Glance, notifications and the app; or (b) a template image for the cells with a colored signal over it, accepting 2.1:1 to 2.6:1 on tinted bars. Suggestion: **(a)**. It reverses "this is the only way color enters the menu bar mark" (design system §3) and "the signal keeps its color" (screen-spec A1), but it follows the rule those sentences rest on: the shape carries the meaning without color. It also gets what the system does for template images for free: the highlight when the menu is open, dimming on an inactive display, and the bar's own tint.
3. **The held pause** (finding 2). Suggestion: two 2 pt bars with a 3 pt gap, in the same 7 pt box. It stays on the pixel grid at 1× and 2×, and no longer equals four joined cells.
4. **Paused cells** (finding 4). A 3 pt hollow square does not read at 1×. The renders show one alternative, a 1 pt dash per cell ("nothing flowing"); design may prefer another. Whatever it is must differ from both a lit and an unlit cell at 1×.
5. **Motion in the bar.** Design system §8 has the meter cross-fade each cell when it updates. Every frame of a fade costs a full update of the status item (§5), so a 200 ms fade multiplies the cost of each change by about six (3.2% to 4.3% of a core at one change a second). Suggestion: the meter cuts to its new picture, as it already does with Reduce Motion. The single pulse when Held appears is a handful of frames once, and can stay.
6. **Small things.** The recording dot (4 pt) cannot be centered on a 15 pt grid at 1×; it sits half a point high, or it becomes 3 pt or 5 pt. The octagon reads as a filled disc at true size, which is acceptable because solid against hollow is what tells Stopped from Review waiting.

## 9. Doc changes proposed

Not made in this ticket, because each follows a decision above or is the lead's to make.

| Document | Change |
|---|---|
| `docs/engineering/spikes/README.md` | Add the row: `\| S5 Menu bar meter \| [S5-meter.md](S5-meter.md) \| [`Scripts/spikes/s5-meter`](../../../Scripts/spikes/s5-meter) \|` |
| `docs/engineering/architecture.md` §7 | After "Redraw only when the quantized state changes": add that the app never assigns an image when the picture is unchanged (even the same image object costs a full update), keeps one image per picture, sets the accessibility value only when it changes, and puts no animation frames in the status item. Note that on macOS 27 AppKit mirrors the item to every display's menu bar, so the cost grows with the number of displays (**Verify** on one display) |
| `docs/design/design-system/tokens.json`, `size-bar-glyph` | "0.5px inset" becomes "inset snapped to the device pixel grid: 0 at 1×, 0.5px at 2×" (ask 1) |
| `docs/design/design-system/README.md` §3, §8 | Per asks 2 to 5: whether color enters the bar; the pause and paused drawings; the meter cuts instead of cross-fading |
| `docs/design/screen-spec.md` A1 | The bar is 22 pt by `NSStatusBar.system.thickness` on macOS 27.2, not 24; the color sentence per ask 2; replace "Still to check in the build" with a link to this report once the owner's screenshots are in |
| `docs/design/handoff/design-outcome.md` §7 | Engineering question 2 is answered here, pending the screenshots |
| `docs/planning/roadmap.md` §3 | S5 is done once the screenshots are in |

Where these stand after M1-10 (10 December 2026), built to this report (`../../decisions.md` #43): the rows for `spikes/README.md` and `architecture.md` §7 are made, §7 as the status item was built (it sets the spoken label, not a value, and only with a picture). The design rows wait for the owner's screenshots and design's answers to the asks in §8; the rows for `tokens.json` and `roadmap.md` are the lead's.

## 10. Keep the plan, or change this

**Keep the plan**: one combined status item with a template image, redrawn only when its quantized picture changes (`architecture.md` §7, BAR-1). It fits NFR-1 only with that rule; a meter that updates every second would not leave room for anything else.

Change:

1. **Snap the meter's inset to the device pixel grid** in the M1 meter ticket. Ask design to agree the token text (§8, ask 1).
2. **Put no color in the menu bar mark** unless the owner's screenshots show the colored signal holding up on tinted bars (§8, ask 2). Draw the whole meter, signal included, as one template image.
3. **Cut instead of cross-fading** in the bar (§8, ask 5), and treat "never touch the status item when the picture is unchanged" as a requirement of the M1 meter ticket, with a test that counts assignments.
4. **Measure meter updates per minute with the real samplers** in M1, alongside the app's CPU at the one-second rate, since NFR-1 now depends on that number.
5. **Owner:** take the screenshots in §7. They decide asks 2 to 4 and replace the renders.
6. **Design:** the held pause and the paused cells (§8, asks 3 and 4).

Not tested here: a 1× display (renders only), a single display, overflow when the bar is full (all ten showcase items fitted and were reported visible), Increase Contrast (unlit cells at 40%), and the highlight when the item's menu is open.

## 11. How this report was checked

The prototype prints only its own measurements and the menu bar's thickness, scale and appearance name; it reads nothing about other apps. Before committing, the report, the renders and the prototype were searched for the account name, the Mac's host name, home folder paths and the Mac's model identifier:

```
grep -rn -i -E "$(id -un)|$(hostname -s)|/[U]sers/|/[h]ome/|Mac[0-9]+,[0-9]+" docs/engineering/spikes/S5-meter.md Scripts/spikes/s5-meter/Sources Scripts/spikes/s5-meter/README.md Scripts/spikes/s5-meter/run-cost.sh
strings -n 6 docs/engineering/spikes/S5-meter/*.png | grep -i -E "$(id -un)|$(hostname -s)|/[U]sers/"
```

Both return nothing. The PNGs carry only their pixel density, no other metadata.
