# Views: input model, rules, and checking a view against its frame

How the interface in `Packages/SightUI` takes its data, the rules its views keep, and how a view is checked against its Claude Design frame. Written with M1-11 (Glance, vitals regions: A3, A5), the first screen ticket. Later screen tickets follow it and add to it.

## 1. The input model

`SightUI` may import only SwiftUI and `SightCore` (`architecture.md` §3), so a view never sees the sampler. The app maps the sampler's output into plain `Sendable` value types (`VitalsMapping` in `SightPresentation`, from M1-10), and every vitals screen takes the same ones: the Glance strip (M1-11), the metric dropdowns (M1-12) and the System section (M1-13).

| Type | Holds | From the sampler |
|---|---|---|
| `VitalPoint` | a time and an `Observed<Double>` | `MetricPoint`, field for field |
| `VitalSeries` | points and `ObservationGap`s, both put in time order, and the interval the source is read at now | `points(of:since:)` and `gaps(of:since:)`, from a little before the window so a slow source still draws from the left edge; the interval from the source's `SamplingRule` in force (`interval(isWatched:)`), in seconds |
| `VitalAvailability` | not answered yet, unavailable (with a `VitalUnavailableReason` when the source gives one), available | `capabilities(of:)`: `nil` is not answered yet; `hardwareAbsent` is `notOnThisMac`, `interfaceMissing` is `notSupportedBySystem` |
| `VitalUnit` | fraction, bytes per second, bytes | the metric's name |
| `VitalMetric` | unit, availability, series | |
| `VitalReadingState` | not read yet, unavailable, no reading (with the gap's reason), a value | derived from the metric, never stored |
| `VitalReadout` | what is drawn, what VoiceOver says, the trend | derived, with the formatter |
| `MeterPicture` | four row levels from 0 to 4; `cells(multiple:)` maps them to sixteen rectangles, apart from any drawing, and `cells(multiple:scale:)` puts them on a display's pixel grid | `MeterQuantizer` (`SightPresentation`) turns the vitals into levels, with damping (spike S5 §6; §6.3 below); `MeterGlyph` draws the menu bar from the same cells |
| `GlanceStatus` | the status sentence and its optional second line, as text | composed outside `SightUI` by `GlanceStatusText` (`SightExplain`, from the copy guide's §4 patterns) and wrapped by `GlanceFeed`; the previews pass the copy guide's samples |
| `GlanceVitalsTile`, `GlanceVitalsModel` | the tiles, and "now" | `GlanceFeed` (`SightPresentation`, §6.4) picks the tiles: battery, or disk once the battery source says the Mac has none (`hardwareAbsent`). The disk tile is the startup volume's (`DiskSpaceFacts`), and takes free space in bytes and, for its line, free space as a share of the disk; free is `disk.space.available`, the figure Finder shows (`vitals/disk.md` §3) |
| `CPUDropdown`, `MemoryDropdown`, `MetricDropdown` | a dropdown's metrics, facts and top users, "now" and the span its chart shows (`DropdownSpan`, one hour for now) | the CPU and memory sources' metrics as `VitalMetric`; the core count, boot time and installed memory from their facts (`VitalsProvider.facts(_:)`); memory pressure as `MemoryPressureState`, not read yet until its first change (`vitals/memory.md` §3.3) |
| `ProcessList` | the top five apps and lone processes, up to four processes under each, whose processes the list covers, how many could not be read or have no figure yet, and for CPU only the share no listed process accounts for (a memory list drops it, decision #33). The list puts its rows in one fixed order whatever order they come in: the largest figure first, a figure that cannot be right in its unit last, and rows that tie by their shown name, then by id | the per-process sampler's snapshot, ranked by the app (`topGroups`); CPU in cores divided by the core count, so a figure is a share of the whole Mac's CPU |

The model types are `Sendable`, `Codable` and `Hashable`. Decoding keeps the initializers' rules: points and gaps in time order, meter levels from 0 to 4, at most four tiles.

"Now" is passed in, never read from a clock in a view, so a preview, a test or demo mode shows exactly one moment.

`VitalUnit` has two units more for the dropdowns: memory in binary units (`memoryBytes`) and a load average (`load`).

The previews' sample data (`GlanceSamples`) and the previews are compiled into debug builds only (`#if DEBUG`); nothing in `Scripts/check` builds the tests in release.

## 2. Rules the views keep

- **Sentences are inputs.** A sentence that says what is happening ("All quiet.", "2 agents working.", "This Mac is offline.") is composed outside `SightUI` and passed in; `SightUI` composes no status sentence and counts nothing into words. The fixed words of a view (labels, buttons, the first-run block's copy, the words for a state such as "No reading") stay with the view, in its text enum (`GlanceText`, `VitalsText`). This is how the interface rule "Sentences come from `SightExplain` templates" reads for M1-11. The VoiceOver readouts of a number ("23%, steady"; "Received, 4.2 megabytes per second, rising.") are still put together in `VitalsText` for now. **Proposed for M2-10:** move them to `SightExplain` with the other templates.
- **Unknown is never zero.** Not read yet, unavailable, no reading, and a value that cannot be right each have their own look and words (copy guide §5, "A vital without a value"). Each takes the value's line, so a tile does not move when its state changes. An unavailable value says only the cause the model gives, in VoiceOver and in the help tag.
- **A line breaks at a gap or an unknown reading.** Two neighboring points are joined only when both are known and can be right in their unit (`VitalUnit.value(of:)`: finite, not negative, and for a share no more than 100 percent), and no gap starts strictly between them. A share above 1 by no more than rounding error (`VitalUnit.fractionRoundingError`, 10⁻⁹) is 100 percent; one further above is a value that cannot be right, shown as "—" and never clamped, so a tile never shows more than "100%". The first point at or after a gap's start ends the gap there (`architecture.md` §6.3), so a gap a point has already ended breaks nothing after it. A series is inside a gap now when a gap started after its newest point.
- **Nothing is drawn where there is no data**: no baseline, no zero. A lone reading between two breaks is a dot.
- **A slow source's line reaches now.** The newest value is held flat to now while its reading is no older than the series' read interval plus `VitalSeries.holdSlack` (2 s: one for the sampler's one-second grid, one for the read, since a point is dated when its read began). So the disk, read every 30 seconds, does not stop partway across the tile. Nothing is held across a gap, an unknown reading or a value that cannot be right, by a source that cannot read, or without an interval.
- **A value is current only while it is recent**, by the same limit as the hold: a source that stopped without a gap recorded shows "No reading" once its newest reading is older than one interval plus the slack, not its last value beside an empty line. A series without an interval (only tests build one) has no limit to judge by.
- **No reading in the window, no line and no trend.** A line needs at least one real reading inside the minute it draws. A source read hourly whose newest reading is fifty minutes old still shows that value, while it is recent, but draws no line, and VoiceOver says the value without a trend.
- **The window ends now.** A point dated after now (the Mac's clock was set back) is ignored: it is not drawn, does not set the scale, and is not the value shown.
- **Scales are honest.** A fraction is drawn from 0 to 100 percent, fixed, so a CPU at 23 percent sits low and small changes stay small. A rate is drawn from zero to the larger of its line's highest point in the window and 100 KB/s (`SparklineScale.rateFloor`), so idle traffic stays near the bottom and no line is drawn past the top, where it enters the window included. Series drawn together share one scale: received and sent compare.
- **Trend is what the line shows.** The mean height of the line's points in the last third of the window against those in the first third, on the line's own scale; a tenth of the height or more is rising or falling, less is steady, and with no point in either third there is no trend yet. The line's points are its readings in the window, where it crosses the left edge, and the value held at now, so a healthy source read every 30 seconds has a trend. A VoiceOver user hears what a sighted person sees, and there is no second set of thresholds to keep in step. It never looks past the window drawn. A series on a scale of its own has a least span, so idle noise is steady: a fraction spans 0 to 100 percent, a rate at least 0 to 100 KB/s. Tests hold a flat series with noise to steady.
- **A number is never cut.** The widest text each tile can show (the largest value of every unit, both network lines, every word and label) is measured against the narrowest tile's 70 pt in a test, so a change of font, padding or wording fails there instead of showing an ellipsis. Rates in tiles take the compact form (copy guide §7).
- **Numbers go through `SightFormatter`.** `byteRateQuantity`, `byteSizeQuantity` and `memorySizeQuantity` give the number and the unit apart, with the unit in words for VoiceOver, from the same code as the one-string forms, so the text is identical.
- **Observed text** (a volume or interface name, later a process or host) is shown through `ObservedString.displayText` (in `SightCore`, so notifications use it too) and `Text(verbatim:)` only: never formatted into a string that is then interpreted, and never a key into the file system, a pattern, a log or a store (CLAUDE.md, hard rule 4). Holding it as an identity inside a view's own state is fine: a top users' row is identified by its app's bundle path (`ProcessList.RowID.app`), which keeps a row open while the list updates and orders rows that tie, and is never opened, matched or logged. `displayText` turns line breaks and tabs into spaces, takes out other control characters and every default-ignorable code point (zero-width spaces, U+FEFF, fillers, tag characters, the direction marks, embeddings, overrides and isolates), and keeps everything else. A zero-width joiner or non-joiner stays only between two non-ASCII scalars that are not white space, so "Claude", a joiner, " Code" equals "Claude Code"; a variation selector stays only after a scalar it can vary. Taking out tag characters shows the three flags built from tag sequences as a plain black flag; that cost is accepted. When nothing is left but white space, default-ignorable code points and U+2800 (the blank Braille pattern), it gives `nil`, not words: `SightUI`'s `ObservedText` shows "No readable name", and a notification will say it in its own text.
- **A chart's scale** (the dropdowns, M1-12) follows the same rule for a share, 0 to 100 percent, whatever the frame's axis shows. Another unit runs from zero to a round top: the smallest of 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6 and 8 times a power of ten, in the unit it is written in, that leaves at least a tenth of the height above the highest point of its lines, and never below the floor the sparklines keep (100 KB/s for sizes and rates; one for a load average). So a 9.8 GB peak gives a top of 12 with "GB" in the title, as A7b shows (`SparklineScale.chartTop(peak:unit:)`).
- **A bar beside a figure** (the top users) is the figure's share of the Mac's own figure where one exists (CPU in use, memory in use), and VoiceOver says so ("22% of CPU in use"). The two come from separate reads, so a figure above the Mac's figure draws a full bar and is read alone, with no share: no share above 100% is ever read. A figure that cannot be right in its unit shows "—" with no bar and no share, and is read "no valid reading" (decision #37 d). A figure is never cut: its column is 48 pt at the least and widens for a longer one.
- **A bar's parts stay within their shares.** Each part of a bar is cut to its own rectangle, so a striped part never paints over its neighbor or past its share. A bar that cannot be drawn (the bar of installed memory, with a part unknown or parts that add up to more than is installed) leaves no empty band: its row, line and all, is left out.
- **Nothing animates.** Values and lines change in place, so Reduce Motion has nothing to turn off. A view that adds motion later checks `accessibilityReduceMotion` and cuts instead.

## 3. Accessibility

- A vitals tile is one element. VoiceOver reads its label ("CPU"), then its value and trend ("23%, steady"). The network tile reads both directions in words ("Received, 4.2 megabytes per second, rising. Sent, 310 kilobytes per second, steady."), or a shared state once ("not read yet"). The arrows are drawn and never read.
- A tile becomes a button only when it has somewhere to go (the dropdowns, M1-12), so no tile is a button that does nothing. The mode control and "Pause agents" (M3) are slots only: nothing that does nothing is visible in the M1 popover. **A control with nothing to do is not shown** (a lead's ruling on M1-10): every callback of Glance's views is optional and one left out hides its control, a footer with no control is left out with its line, and the first-run block is left out without "Turn on". So in M1 Glance has no control at all (§6.4).
- **The Glance panel** (§6.4) is named "Glance" (A5; `GlanceWindow.accessibilityLabel`). VoiceOver reads the header as one heading (the meter hidden), then the tiles left to right, each its label then its value and trend; the first-run block's region and the footer follow once they have something to do. Escape closes it. When it has controls, Tab and Shift-Tab move between them, Space and Return press them, and the first takes focus when Glance opens; in M1 there is none, so the hosting view takes the keyboard and Escape is all it answers.
- The Glance header reads as one heading: the sentence and its second line. The meter beside it is hidden from VoiceOver, because the sentence says what it shows.
- The first-run block is a named region, "Network visibility", with its title as a heading.
- A dropdown's header reads as one heading: the metric's name, then its value and second line ("Memory", "61%, 15 gigabytes used of 24 gigabytes"). A chart is one element: its name and span ("CPU, last hour"), then each series' value and highest point. The per-core bars, the user and system bar and the bar of installed memory are one element each, with every part in words. The load averages are one element, "Load average" with each value and its span; the label beside them is hidden, as the uptime's is, so it is not read twice. The pressure reads "Pressure, not reported yet" until the system first reports a level. A top user's row reads its name, then its figure and what its bar is a share of; its chevron is a button of its own ("Show the processes behind Xcode"). What a list covers is a row and an element a line ("Covers, Your processes"; "Could not be read, 214"). The bars beside a number are hidden, and "Not in this list" carries its explanation as a hint. The back button reads "Back" and answers Command-[. Every fixed word is in copy guide §5.
- **Where the spoken text is put together.** Every label, value and hint a dropdown composes from more than one piece is built by a function in `DropdownSpoken` (and the headers' second lines by `CPUDropdown.detail(_:)` and `MemoryDropdown.detail(_:)`), which the views attach and `DropdownSpokenTests` pins word for word. Whether each view attaches the right one needs an accessibility harness, which is M1-17's.
- Increase Contrast: colors follow the asset catalog, unlit meter cells included (40 percent); quiet buttons gain an outline and sparklines take `stroke-sparkline-contrast`; Glance's rim becomes opaque `surface-0` with a `line-strong` outline, as it does with Reduce Transparency (`GlanceChrome`, through Sight's own switches `sightIncreasedContrast` and `sightReducedTransparency`, checked by `GlanceChromeTests`). How each is tested: the outline and the stroke width through Sight's own switch (`sightIncreasedContrast`), which a test can set, by the fill tests (§5.1); the colors by `ColorSetTests`, which checks each color set's high-contrast variants against `tokens.json`, because the compiled catalog gives them only to an app running with the setting on.

## 4. Sizes that are not tokens

Colors, type, spacing, radius and strokes come from the generated tokens; `stroke-*` and the `control` type style were added for this ticket from what the design already stated (`design-outcome.md` §4). What remains are sizes the screen spec states for this one screen, and what follows from them, in `GlanceLayout`, each citing its source:

| Value | Source |
|---|---|
| Header 56, strip 76, footer 44 | `screen-spec.md` A3 |
| Content 348 wide, corner 10 | `size-popover` less the 6 pt rim; the concentric rule (`design-outcome.md` §3, §4) |
| Sparkline 16; 12 in the network tile | A3 |
| Network rate lines 16, as one block | Follows from the strip: 8 + 12 + 2 + 32 + 2 + 12 + 8 = 76 |
| Placeholder block 36 × 10 | F1's skeleton |
| Meter at twice the bar glyph | `size-bar-glyph`'s parts (3, 1, 0.5) in `MeterPicture.BarGlyph` |
| Glance 6 pt under the menu bar item | A5: the frame's 6 px between the bar and the popover (`GlanceLayout.gapBelowItem`, M1-10) |

The dropdowns (M1-12) take the header and footer from `GlanceLayout` and the rest from `DropdownLayout`, each with its source in the frames A7a and A7b: the 640 pt limit (A7, A4), the chart 72 with its 30 pt column of axis labels, the per-core bars 32 and at most 16 wide, a bar beside a figure 6 and the bar of installed memory 10, the top users' columns (20 icon, 64 bar, 48 figure), the pressure label's 64, a legend key's 14 × 2 line, and the dots of a third series (1 on, 3 off) and stripes of a third bar part (2 and 2). The second series' dash and the second bar part's stripes are the stroke tokens.

The 1 pt hairline is `HairlineDivider.width`. Letter spacing on `stat` (−0.01 em in `sight.css`) is not in `tokens.json` and is not applied; SF Pro's own tracking for its size applies.

## 5. Checking a view against its frame

The frames are HTML and are never ported, so the check compares the native view with numbers read off the frame and with an image a person has compared with the frame. Both run in `swift test` for `SightUI`, with no dependency.

### 5.1 Geometry and fills, everywhere

Parts of a view report where they were laid out with `frameProbe(_:)`, which does nothing unless a test turns on `frameProbesEnabled`. A test renders the preview with `ImageRenderer`, collects the rectangles, and compares them with the frame's numbers (`GlanceGeometryTests`): the content width, each region's height, the tiles in equal columns (four, and three with no empty column), each tile's insets, label, value and sparkline, and that nothing runs into a tile's bottom padding. Sizes the frame fixes are checked to half a point; sizes that text sets, to a point.

The same render is sampled where a probed part has a solid fill (`GlanceFillTests`): the surfaces of each region, the dividers, a lit and an unlit meter cell (the unlit one composited over `surface-0`), and a sparkline's stroke. Each must be its token's color within 2 of 255 on every channel, in light and dark. Because the pixel layer (§5.2) is skipped on a release other than the references', these checks also cover what it would otherwise be the only guard for:

- **Stroke width.** A flat line is placed so its center falls a quarter pixel into a row at 2×. One pixel row out from the middle is then half covered by a 1.25 pt stroke and wholly by a 1.75 pt one, so a change of width changes that pixel.
- **The dash.** Along the middle of the second (sent) line, every 5 pt holds one stretch nearer the surface than the ink, ten in 50 pt; along the first line, none.
- **Text color.** In each probed run of text (the status lines, a tile's label and value, a button's title), the pixel farthest from the background is compared with the text's token. At 2× each of these glyphs has a stem that covers whole pixels, and a whole pixel is the token's color whatever the rasterizer does at the edges, so this does not depend on the release. It passes on macOS 27.2; CI's runner shows it on whichever 27.x it lands on. If a release ever draws one of these strings with no whole pixel, the check moves to the pixel layer and this note says so.

Each of these was checked to fail when the view changes: no dash, a 3 on 3 off dash, the standard width under Increase Contrast, no outline, a label in `ink-2`, a second line in `ink-3`.

To add a screen: give its regions and key parts a probe name, write the numbers from the frame into a test, say in the test's comment where each comes from, and sample its fills. The dropdowns do so in `DropdownGeometryTests` and `DropdownFillTests`, with the helpers both fill tests share in `FillCheck`. Their fill tests also check that a striped part of a bar has none of its color in a band just past its edges, that the dots between the load averages are in `ink`, and that the pressure before its first report is text in `ink-2`. A key a render cannot show is pinned as a constant the view is given (`DropdownKeys.back`, in `DropdownScaffoldTests`). Sending the key to the view in a window would test that the button carries it, but that needs AppKit, which `SightUI` and its tests may not import (`architecture.md` §3); whether the view attaches it is checked with the accessibility pass (M1-17).

**A region that scrolls draws nothing into an image.** `ImageRenderer` leaves a SwiftUI `ScrollView` empty on macOS, so the dropdowns' previews, frame checks and references set `dropdownHeightLimit` to infinity and draw the whole content. One geometry test keeps the limit and checks that a tall dropdown stops at 640 pt with its header and footer in place.

### 5.2 Pixels: a guard against change

**This layer does not check a view against its frame. A person did that once, when the reference was recorded; the test only says whether the view still draws what was recorded.** A green test is not "matches the design".

`ReferenceImages` renders each preview at 2×, in light and dark, and compares it with `Packages/SightUI/Tests/SightUITests/References/<view>-<theme>.png`. `References/recorded.json` says which macOS release drew them.

- **Recording.** `SIGHT_RECORD_REFERENCES=1 swift test --package-path Packages/SightUI` writes the images and fails on purpose, so a recording never passes unseen. The pull request shows the images, and the reviewer compares each with its frame on the canvas. The images hold only their size and color space, nothing about the Mac that drew them.
- **Comparing.** Strict: no pixel may differ by more than 2 of 255 on any channel. There is no budget of differing pixels, because a share of pixels large enough to absorb noise also hides a wrong divider or a missing dot. Loosen only with evidence, and write the evidence here. So far there is none to write: the same view drawn twice gives identical pixels (tested). A failed comparison writes the image it drew and a difference image (red where pixels differ) to `Packages/SightUI/.build/frame-checks/`.
- **Another macOS release.** The system draws text, and glyph rasterization moves pixels at text edges between releases. Where the macOS major and minor version differ from `recorded.json`, the comparison is skipped, and the test report and `Scripts/check` print one line saying so and why. The geometry and fill checks still run. A contributor on another release records again, and the reviewer looks at the new images. CI's runners for the image `xcode-27-arm64` are not all on one point release: on 9 Dec 2026 one ran macOS 27.0 and skipped this layer with its line, and another ran 27.2 and matched the references recorded for this pull request, on 27.2, within 2 of 255. That match is the evidence for the strict tolerance so far.
- **A fixed environment.** `FixedRendering` sets everything a render reads that SwiftUI lets a view set: color scheme, text size, bold text, layout direction, locale, calendar, time zone, the window's active state, enabled, the formatter, and Sight's own Increase Contrast switch (SwiftUI's cannot be set, so the views read Sight's first). `ImageRenderer.scale` sets the display scale. The views use no system accent or highlight color.
- **What can still come from the Mac**: the macOS release and its fonts (hence the skip); the asset catalog's Increase Contrast variants, which follow the system's setting if it reaches the test process; the font smoothing setting; Reduce Motion, Differentiate Without Color and Invert Colors, which SwiftUI does not let a view set (these views read none of them; Reduce Transparency, which `GlanceChrome` reads, is fixed off through Sight's own switch, as Increase Contrast is); and the preferred languages, once `SightUI` has a localization other than the base.

### 5.3 Alternatives not taken

- **swift-snapshot-testing.** A dependency, and its core is the same render and compare.
- **Rendering the HTML frames with WebKit and comparing with them.** The product never ports HTML, and WebKit's text, borders and glass differ by design.
- **Screenshots of the running app with XCUITest.** Needs the app target and window server access, is slow, and belongs to the tickets that present the views.
- **A budget of differing pixels** (0.5 percent was proposed). Hides a wrong divider or a missing dot.
- **Perceptual hashes.** Blind to a one-pixel line or a wrong token.
- **Masking text as blocks.** Adds a test-only path through every text view, and still moves when a font's advance widths change.

## 6. Where the build departs from the frames

### 6.1 Glance (M1-11)

For design to look at and object to:

- **Tile padding across is 8 pt (`space-2`), not the CSS's 10.** 10 is off the spacing scale. Text in a tile has 70 pt instead of 66.
- **The network rates touch.** The frame's two 16 pt lines had a 2 pt gap and overflowed the 76 pt strip by 2 pt; as one block they fill it exactly.
- **The first-run block's gaps are 4 and 12, not 6 and 6 + 6.** 6 is off the scale; 4 (`space-1`) and 12 (`space-3`) are the steps beside it (lead's ruling). The block is 122 pt, 2 less than the frame's 124, and the popover 2 pt shorter.
- **The header meter is 32 pt, the spec's size (A3 §1), not the frame's 30** (`.s32` in `sight.css`: four 6 px cells and three 2 px gaps). It is the menu bar glyph at twice its size, with its 0.5 pt inset, so the status text starts at 56, not 54.
- **"Unavailable", not "Not available".** Chosen when a tile had 66 pt for text, before its padding across went to 8 pt: "Not available" in `caption` is 68 pt wide and did not fit then. It would fit the 70 pt now with 2 to spare; the word stays (lead's ruling): one word, 61 pt, and the cause goes to VoiceOver and the help tag.
- **"↓ No reading" sets its word in `micro`**, the style of that line's units, so it fits the narrowest tile.
- **Rates in tiles take the compact form** ("<1 KB/s", "0 KB/s", copy guide §7); F1's offline frame shows "0 KB/s", which the compact form keeps.
- **The disk tile** (a Mac without a battery) is not in any frame. It is built to the pattern of the other tiles and waits for design's eye: the label "Disk free", the free space with its number in `stat` and its unit in `micro`, and a line of free space as a share of the disk, on a fixed scale, so its trend is the free space's.
- **The mode control and "Pause agents"** are M3's. The view has their places; M1 shows neither.
- **A3's actors** are M2's. Until then the calm view has no middle region: header, strip and footer meet, with one line between each, and no empty band. A strip with fewer than four tiles gives them equal columns, with no empty one.
- **The glass rim and its radius** are `GlanceChrome`'s, and the shadow is the panel's (M1-10, §6.4). This view is the solid content inside them.

### 6.2 Metric dropdowns (M1-12, first part: A7a, A7b)

For design to look at and object to:

- **Drawn by no frame: the swap in Glance.** A3 §2 says a tile opens its dropdown in place, with a back arrow; the A7 frames show the dropdowns under separate menu bar items (A2, later). In Glance the caller swaps the popover's content for the dropdown: a quiet back button with a left chevron leads the header, 8 pt in, and the title starts at 48; the dropdown's footer takes Glance's place. What Escape does belongs to the popover's window (M1-10).
- **No footer yet.** "Open System" appears only once the System section exists (M1-13): nothing that does nothing is visible.
- **No range switch.** The 24 h and 7 d ranges need the metrics store, which no view reads yet; the chart shows the last hour and its title says so. Without the switch the title row is 14 pt, not 34, so a dropdown is 18 pt shorter.
- **The CPU chart runs to 100%**, not the frame's 60%: a share is drawn on a fixed scale (§2). The memory chart's top follows the rule for other units (§2), which gives A7b's 12 for its 9.8 GB peak; another peak gives another top.
- **Gaps snapped to the scale.** Under the chart's title 8, not 6; between the chart and its axis labels 4, not 6, so the time axis ends 34 in from the right, not 36; between two cores' bars 2, not 3; between a legend key's line and its label 4, not 6 (`.key`). The span's start, the legend and "now" are 12 apart, as are the legend's keys: A7a's gaps, used for every chart; A7b's 10 between keys is off the scale.
- **The span's start** is a clock time in the person's format ("9:02 AM" in US English), where the frames show "09:02" (copy guide §7).
- **The section label** ("Top users", the frame's `.lbl`, 11/14 semibold) is set in `caption`, the nearest type token, in `ink-3`.
- **Chart strokes** are the sparkline's width (`stroke-sparkline`, 1.25; 1.75 with Increase Contrast), not the frame's 1.5, and the second series' dash is the stroke tokens' 3 on and 2 off, not the frame's 4 and 3.
- **A7a.** The bars are in the kernel's order under one label, "Cores", with no grouping by kind and no per-kind figure. Each bar has its own piece of baseline, so a core with no reading leaves a gap instead of reading as zero. The second line is the core count, not the chip's name, and there is none for a count that cannot be right (never "0 cores"). Uptime reads "6 days", as every duration does, not "6 days 4 h".
- **A7b.** The pressure has no bar. Until the system first reports a level, which can take a whole session, it reads "Not reported yet" in `caption`, `ink-2`: no frame draws this state, and a skeleton would claim something is loading. The bar of installed memory has app, wired and compressed and leaves the rest unfilled and unlabeled; when a part is unknown or the parts would not fit it is not drawn, and its row and line are left out, so the rows of parts move up 27 pt. The second line reads "15 GB used of 24 GB": a size of 10 GB or more has no decimal (copy guide §7). Memory used above installed memory cannot be right and reads "— used of 24 GB".
- **Top users** are by app, not by actor (M2), five of them, with an app's largest four processes and "N more". A row's icon is a neutral glyph, one for an app and one for a process outside an app: an app's own icon would mean opening a file at a path read from the system. A figure above the Mac's own figure draws a full bar; one that cannot be right draws none (§2). Percentages have no decimals ("3%", "<1%"), where the frame's processes show "6.1%".
- **Drawn by no frame: what a list covers** (decision #33). Under the rows, a row a line: "Covers" with "Your processes", "Could not be read" with its count, "Not measured yet" with its count when some have no figure, and for CPU "Not in this list" with its share. Each is a label in `caption`, `ink-2`, and a value in the figures' column in `data`, `ink`, as A7b sets "None" beside "Swap used".
- **Height.** Five rows, one of them open, and the rows that say what the list covers make A7a 697 pt drawn whole: past 640 the middle scrolls between the fixed header and footer, as A4 does. A7b is 630 pt.
- **Light.** Only A7a has a light frame. A7b's light image follows A7a's light parts and the tokens.

### 6.3 Menu bar meter (M1-10)

Design-system §3 says how each row of the meter fills, not where its boundaries fall. `MeterQuantizer` in `SightPresentation` uses these, which are **provisional** (`../decisions.md` #43), pinned by `MeterBoundariesTests` and asked of design:

- **CPU.** The ceiling of the share ÷ 25%: 1–25% is one cell, 26–50% two, 51–75% three, 76–100% four. No cells only at 0.
- **Memory.** One cell below 50% in use and two from 50%, at normal pressure and until pressure is first reported; three at warning and four at critical, whatever the share.
- **Network.** Received plus sent, ⌈4 · ln(rate ÷ 1 KB/s) ÷ ln(peak ÷ 1 KB/s)⌉, from 0 to 4, so no cells at or below 1 KB/s. The peak is the highest rate of the last hour, at least 100 KB/s, kept as the highest of each of 60 minutes and filled from the sampler's hour at start.
- **Agents.** No cells until M2.
- **Damping** (spike S5 §6.2). A row changes level when its value is past the boundary by 3 points of a share (on the network row, 3% of its log scale), or has been past it for two reads in a row. The first value, and the first after a stretch with none, shows at once.

For design to look at and object to:

- **A row with no current value is unlit** (`../decisions.md` #43): not read yet, unavailable, no reading, a reading too old to stand for now, or one that cannot be right. It looks like a row at zero, so the item's spoken label names no value ("16x Sight, vitals only") and Glance says the row's state in words. Design may want a mark of its own for it.
- **The sample hour at 10:02 shows CPU one cell, memory two, network four**, where A5 draws two network cells. 4.2 MB/s received and 310 KB/s sent is the hour's burst, near its peak of about 5.5 MB/s a minute before: on the scale above that is 3.9, four cells. A5's two cells do not follow from the sample's figures on a scale against the recent peak (`MeterDemoHourTests`, and through the app's own wiring and mapping, `VitalsWiringTests`).
- **The inset is snapped to the device pixel grid**: 0 at 1× and 0.5 pt at 2× for the menu bar glyph, where `size-bar-glyph` says 0.5 px (S5 §1, finding 1). The 32 pt header meter keeps its 1 pt inset at both.

**In the bar, as built (M1-10, second part).** Where the readings come from and when the item changes:

- **Provider and "now".** `VitalsWiring` makes them in one place. Live: the seven sources on a `VitalsSampler` on the continuous clock, and the Mac's clock. Demo mode: `DemoSession.vitals` and the demo clock, with no source made, no sampler run and no store opened (`../decisions.md` #41).
- **Readings.** `MeterFeed` reads each row's metrics from the provider (`MeterReadings`): the points of the last few seconds, the source's gaps, availability from its capabilities (`VitalsMapping.availability`), and memory pressure as `MemoryPressureState`. Pressure the source has not reported yet is not read yet; a value that is not one of the three levels, too old, or inside a gap is no reading. `VitalsMapping.connectivity` gives Glance's second line its `NetworkConnectivity`, or nothing when there is no current reading.
- **When a reading stands for now.** By `VitalMetric.state(at:)` (§2), with the interval the reading was taken at: the one in force, except that a reading taken before the meter's sources were last watched is judged by the slower interval, so a row does not go dark in the second after the displays wake.
- **Once per wakeup.** The picture is worked out once when the meter starts, after the network peak is filled from the hour the provider holds, then once per sampler wakeup (`MeterWakeups`): the samples of one wakeup are dated within microseconds of each other, and a wakeup is complete when every available meter source has a sample or a failed read in it. A wakeup that never completes, as when a read hangs, is worked out when the next one starts; a source that becomes unavailable, and a read that comes outside an open wakeup, are worked out at once.
- **Attention.** CPU, memory and network are watched, read every second, while the meter can be seen (and, while Glance is open, the source of its fourth tile, §6.4), and nothing is watched while the displays sleep or the person's session is switched out (`MeterVisibility`, from the workspace's notifications). Meanwhile the picture is still worked out, so damping and the network peak stay current, but the item is not touched; once the meter can be seen, the latest picture is shown, once (spike S5 §6.7). What the app is not told counts as seen: the item hidden behind others in a full menu bar, or turned off in System Settings. **Verify** whether the status item's window reports that through its occlusion state (S5 §6.7); it is not used until then.
- **The item and its menu** are in `architecture.md` §7. A row with no current value is unlit, as above; a memory share that is not a number is no value, so no cells.

**Cost against NFR-1.** Measured on 10 December 2026 on one Mac (Apple silicon, release build), in two passes of two runs, each run ten minutes after ten seconds to settle: the live wiring's seven sources, the meter's three watched, and the feed, quantizer and presenter, with a counting display in place of the status item. CPU time and wakeups are the test process's own (`proc_pid_rusage`, `architecture.md` §6.5). The item's own cost is not measured: it is the updates per second times spike S5's 3.5 to 8.9 ms of CPU per update (S5 §5). The second pass also counted which rows changed:

| Run | Share of one core | Interrupt wakeups per second | Pictures worked out per minute | Item updates per minute (CPU, memory, network rows) | Item's share | Total |
|---|---|---|---|---|---|---|
| The Mac as it was, other work running on it | 0.150%, 0.113% | 1.01, 1.01 | 60.0 | 12.6; 23.6 (19.9, 0, 5.6) | 0.07–0.35% | 0.22–0.46% |
| Busy: child processes loading a quarter, a half, three quarters and all of the cores, 15 s a step | 0.120%, 0.113% | 1.18, 1.16 | 60.0 | 11.7; 9.2 (2.4, 0, 6.8) | 0.05–0.17% | 0.17–0.29% |

- **Within NFR-1 at one read a second**: at most 0.46% of a core in all, under the 1% the whole app may use at that rate, so the meter keeps one read a second. About half of it, or more, is the item's updates, which S5 says also wake the process about five times each.
- **One picture per wakeup**: 60 a minute, as designed, against about 180 if each source's sample were worked out alone.
- **The CPU row changed up to 20 times a minute** while other work on the Mac wandered around a boundary by more than the damping's 3 points, and the network row 6 to 7 times a minute; memory never. The damping of S5 §6.2 is the lever if that is too lively, for design to weigh with the boundaries above.
- To reproduce (about 21 minutes; `SIGHT_MEASURE_SECONDS` sets each run's length): `SIGHT_MEASURE=meter swift test -c release -Xswiftc -enable-testing --package-path Packages/SightPresentation --filter MeterCostTests`.

**Verify** with a person at a Mac (for M1-17): that the drawing handler runs again at each display's scale and when Increase Contrast changes; that a right-click and a Control-click open the menu under the item, highlighted, and a plain click opens Glance (§6.4); that VoiceOver reads the label and offers both actions; that the item is left alone while the displays sleep and shows the latest picture when they wake; the bar's thickness of 22 pt; whether the status item's window reports being hidden; and that quitting closes the store within two seconds.

### 6.4 Glance in the app (M1-10, third part)

**As built.** The window is in `architecture.md` §7; what it holds and how it is fed:

- **The chrome.** `GlanceChrome` (`SightUI`) is Glance's frame: 360 pt wide (`size-popover`), a 6 pt rim of the system's Liquid Glass (`glassEffect(.regular)`) with `radius-xl` corners, and inside it the solid content, 348 pt wide, clipped to 10 pt corners (16 − 6), with a 1 pt `line` around it (A3's `.pop > .in`). With Increase Contrast or Reduce Transparency the rim is opaque `surface-0` and Glance has a 1 pt `line-strong` outline (tokens.json, `increaseContrast.rules`). `GlanceWindow` gives the app the width, the rim, the corner radius, the 6 pt gap under the item and the name "Glance". `GlanceChromeTests` render it at 360 pt in light and dark, with each setting, and measure the sizes, the line, both corners pixel by pixel along the diagonal against the shapes' own paths, the opaque rim and the outline. Nothing animates.
- **Opening and closing.** `GlanceToggle` (`SightPresentation`) decides, from what the panel and the system report (`GlanceToggleTests`): a plain click on the item opens Glance, a second one closes it; Escape, a click elsewhere (the panel loses key), the item's menu, a change of Space or of the displays, and the meter going out of sight close it. A click on the item that takes key from the panel first closes Glance once and does not open it again. `GlancePlacement` hangs it 6 pt under the item's button, centered, inside the visible frame of its display; when a click comes from another display than the one the item reports, as a click on the item's copy in another display's menu bar may (macOS 27), Glance opens under the click on that display; opened from VoiceOver or the keyboard, the item's own frame decides (`GlancePlacementTests`). The first model is built before the panel shows, so Glance never opens empty.
- **The model.** `GlanceFeed` builds `GlanceVitalsModel` at once when Glance opens, then once a second; closed, it builds nothing and holds no model. The tiles (`GlanceReadings`): `cpu.usage`, `memory.used.share`, received and sent, and the fourth: the battery's charge, or, once the battery source says the Mac has none, the startup volume's free space (`DiskSpaceFacts`) with its line, free space as a share of capacity, read by read. A battery that has not answered keeps its tile, which says it has read nothing yet. Each series holds its points and its source's gaps from the minute the sparkline draws plus the source's slower interval and the slack (§2), so a source read every minute still draws from the left edge. Availability comes from the capabilities (`VitalsMapping.availability`); a source not answered reads "not read yet", one that cannot read "Unavailable" with its cause in VoiceOver and the help tag, and a gap "No reading". **Until the first read after Glance opens, a reading is judged at its source's slower interval** (a lead's ruling), as the meter's are after the displays wake, so a value does not flash "No reading" while a newly watched source comes to its faster interval. The header: "Vitals are live.", with "This Mac is offline." under it only while the network path reads not connected (`GlanceStatusText`), and the menu bar's own picture (`MeterPresenter.picture`), unlit before the first. "Now" is the provider's clock: the demo clock in demo mode. A model equal to the one shown is not assigned again, so the view is not told (`GlanceFeedTests`, `GlanceFourthTileTests`).
- **Attention.** While Glance is open, the fourth tile's source is watched besides the meter's three, through `MeterFeed.setGlanceSources(_:)`, still the one place that tells the sampler what is watched; on closing, it is not. While the displays sleep or the session is switched out nothing is watched, and Glance closes (`GlanceAttentionTests`).
- **Demo mode.** The same feed reads the demo provider at the demo clock's 10:02: 23%, 61%, ↓ 4.2 MB/s and ↑ 310 KB/s, 78%, "Vitals are live." and the meter at (1, 2, 4, 0); the live source factory and the store are called 0 times with Glance opened and closed (`GlanceAttentionTests`).

For design to look at and object to:

- **No first-run block in M1.** A5's "Turn on" has nothing to turn on until M2; a control with nothing to do is not shown (a lead's ruling), so the block comes back with M2. The footer, with "Open 16x Sight" at its right, came with the main window (M1-13, §7): Glance in M1 is the header, the strip and the footer, 190 pt tall with its rim (`GlanceChromeTests`). Pressing the button closes Glance (`GlanceToggle`'s `openingApp`) and opens the window.
- **Centered under the item.** A5 draws the popover 40 px from its artboard's right edge; that places a mock-up, it does not say where Glance hangs. It hangs centered under the item, as the plan says, and moves in to stay on the display.
- **The shadow is the window's own**, the one the system gives a floating window, following the rounded chrome. `shadow-2`'s numbers are not used: the shadow tokens are not generated (design system §11), and a window's shadow is drawn outside its frame.
- **No 1 px edge of ink at 14% around the rim** in the standard look: on the frames it stands in for the glass's own edge, and the system's glass draws its own (`design-outcome.md` §4: `--glass` is a stand-in).
- **Increase Contrast's outline is on the rim's outer point**, inside the 360 pt, where the frame's `box-shadow` draws it outside, so Glance keeps `size-popover`'s width.
- **Corners are continuous**, the system's rounded corners, as every corner in `SightUI` is; the frames' CSS draws circular ones.

**Accessibility.** As §3: the panel is "Glance"; VoiceOver reads the header as one heading, the tiles in order, then "Open 16x Sight"; Escape closes it. The hosting view takes the keyboard when Glance opens, so Escape reaches it, and "Open 16x Sight", Glance's only control since M1-13, is the one that takes focus under full keyboard access. That it does is a **Verify** item (§7.8): if it does not, the fix is a default focus on that button in `GlanceFooter`.

**Cost against NFR-1.** Measured on 10 December 2026 on one Mac (Apple silicon, release build), as §6.3's meter was: the live wiring's seven sources, the meter's feed with a counting display, and Glance's feed building its model once a second with the battery watched, ten minutes per run after ten seconds to settle, the Mac left as it was. CPU time and wakeups are the test process's own (`proc_pid_rusage`); each build is timed. The run with Glance closed is the meter alone, so the difference is Glance's:

| Run | Share of one core | Interrupt wakeups per second | Models built per minute (all changed) | Build time: mean, 99th percentile, longest |
|---|---|---|---|---|
| Glance closed | 0.106% | 1.02 | 0 | — |
| Glance open | 0.145% | 1.93 | 58.8 | 0.23 ms, 3.9 ms, 7.6 ms |

- **Building the model costs about 0.04% of a core**: a quarter of a millisecond a second, with a rare build of a few milliseconds.
- **It adds about one wakeup a second**: the feed's own one-second timer falls between the sampler's wakeups. Building right after each sampler wakeup instead would save it; proposed, not done, since the plan asks for a timer and the cost is small.
- **Drawing is not in these figures.** This package has no interface framework, so `GlanceRenderCostTests` (`SightUI`, debug build) renders Glance whole into an image at 2× 300 times, each from a model one second on: 3.8 to 5.9 ms of CPU a render over three runs. At one a second that is at most about 0.6% of a core. It is an upper estimate: a render into an image lays out and draws everything, where the window redraws only what changed. With §6.3's 0.05 to 0.35% for the item's updates, Glance open would cost between about 0.2% and 1.1% of a core in all; the top of that range is past the 1% NFR-1 allows when idle, which Glance open is not. **M1-17** measures the window's real drawing with Instruments; if it is near that top, the proposal is to build a new model only when a reading or the line's position changes, not every second.
- To reproduce (about 21 minutes): `SIGHT_MEASURE=glance swift test -c release -Xswiftc -enable-testing --package-path Packages/SightPresentation --filter GlanceCostTests`; and the drawing estimate (seconds): `SIGHT_MEASURE=glance swift test --package-path Packages/SightUI --filter GlanceRenderCostTests`. `SIGHT_MEASURE_SECONDS` and `SIGHT_MEASURE_RENDERS` change their lengths.

**Verify** with a person at a Mac (for M1-17), live and with `--demo`:

- That the panel becomes key from a click on the item while another app stays active, with its windows keeping their active look; that Escape closes it, and Command-Q quits.
- That it closes on a click into another app's window, on the desktop, and on another app's menu or menu bar item. If a click into another menu does not take key from the panel, M1-17 decides what closes it; a monitor of clicks outside the app was not added.
- That a second click on the item closes it and does not open it again, and that the item shows pressed while it is open and not after.
- Which display a click on the item's copy in a second display's menu bar reports, and that Glance opens under that click on that display.
- That `glassEffect` draws the rim in the panel over other apps' windows, at both ends of the system's glass setting, and that the rim is opaque with its outline with Increase Contrast and with Reduce Transparency; that the shadow follows the rounded corners.
- That a change of Space, a display added or removed, and the displays sleeping close it; that it shows over an app in full screen.
- With VoiceOver: that pressing the item opens Glance, VoiceOver moves into it and reads "Glance", the heading and the tiles in order, and Escape returns to the item. A non-activating panel may not take VoiceOver's focus by itself.
- The bar's thickness: the gap is measured from the bottom of the item's button, which is taken to be the bar's full height.

## 7. The main window (M1-13, first part: the shell)

The window every section lives in (screen-spec B; B16, B17, X2), built by the first of M1-13's pull requests. The System screens themselves (B16, B17) come after it; until then System's area is empty. Where a choice follows one of the lead's rulings on the ticket's plan, the text says so.

### 7.1 As built

- **An AppKit window around SwiftUI.** `MainWindowController` (`App/`) owns one titled, resizable `NSWindow` with full-size content, whose content is `MainWindowView` (`SightUI`) in an `NSHostingController` with `sceneBridgingOptions = [.toolbars, .title]`: the SwiftUI toolbar items become the window's own toolbar, and the page's title and subtitle the window's title and subtitle. Everything inside is SwiftUI. Why AppKit, a departure from a SwiftUI scene that `architecture.md` §7 records: the window opens from AppKit (the status item, the Glance panel, the app opened again), switches the app's activation policy as it opens and closes, and keeps its frame, and a SwiftUI `Window` scene can be opened from AppKit only through a captured `OpenWindowAction`. Glance made the same call (`../decisions.md` #43 b).
- **Never at launch.** The copy guide's E1: "No window opens." It opens three ways: "Open 16x Sight" in Glance's footer, which closes Glance first (`GlanceToggle.Event.openingApp`); "Open 16x Sight" in the status item's menu, between the demo mode line and Quit; and the app opened again while it runs (`applicationShouldHandleReopen`, from Finder, Spotlight or the Dock icon). Each makes Sight the active app and brings the window to the front, making it if it is closed.
- **The Dock icon and the menu bar.** While the window is open Sight is a regular app: a Dock icon, a place in Command-Tab, and a menu bar, which M2-11's Command-+ and Command-− need. When it closes, Sight goes back to the menu bar only and stops being the active app. The rule is `WindowPresence` (`SightPresentation`), tested over every run of windows opening and closing (`WindowPresenceTests`); it is the owner's to confirm (the plan's O2), and a different answer changes that one type. Glance and the hold prompt are panels and never change it.
- **Closing.** Command-W closes the window and never quits (the window answers it itself, so it does not depend on the menu bar's Close item; `applicationShouldTerminateAfterLastWindowClosed` is false). On close the controller lets the window go, and the window its hosting controller and the SwiftUI tree inside it, so nothing of the window is held while it is closed (NFR-2); only `MainWindowState`'s few values stay. Command-Q quits from the app menu while the window is open. The Settings item and Command-, are removed from the app menu until the Settings window exists (E1), so nothing opens an empty window.
- **Where it opens.** The first open is 1180 × 760, or the screen's room when it has less (never below the minimum), centered. After that AppKit keeps the frame under the name `MainWindow` in the user's defaults and restores it; it keeps a titled window on a screen as it is shown. The window is not restored by the system at login (`isRestorable` is false): it never opens at launch. The minimum is 960 × 600 (`WindowLayout`): the spec's width, and a height that fits two rows of System's panels, a proposal for design.
- **What it remembers.** `MainWindowState` lives as long as the app: the section shown, one depth per section, System's range and System's route. Each launch starts at 1× and an hour (PRD §2: every view opens in plain language). The section is kept in the user's defaults (`MainWindow.section`, the case's name) and comes back only if it is built (`MainSection.restored`). System always opens on its overview, never inside the CPU detail. Choosing a section in the sidebar opens its first page.
- **The sidebar.** A native `List(selection:)` in the sidebar style, named "Sections", fixed at `size-sidebar` with no button to hide it. It lists only built sections, in the frames' order (a lead's ruling: nothing that does nothing is shown), so M1 lists System alone. `MainSection` is the frames' full ordered list with an `isBuilt` flag, so each later ticket flips its own section; the state refuses a section that is not built. A row is drawn from tokens (`SidebarRow`): the section's SF Symbol and name in `ink`; selected, `accent-soft` behind it with `radius-md` corners, the symbol in `accent` and the name at weight 500 (`control`); with Increase Contrast, a 1 pt inset `accent` line. The glass is the system's sidebar material; with Increase Contrast or Reduce Transparency the list is drawn on opaque `surface-0`.
- **The toolbar.** Solid on `surface-0` with a hairline, as the frames draw it (X2, design-outcome §3: "the sidebar is the only glass in the window"); the design system's §6, which calls the toolbar glass, is to be corrected. Its items, in the frames' order: the back button on a detail page, read "Back to System" and answering Command-[ (`WindowBackButton`); the title in `heading` with the subtitle under it in `caption`, `ink-2` (`WindowTitle`); the section's range control (System's `SystemRangeControl`: 1 h, 24 h, 7 d and 30 d, one range for every chart in System; M2's sections fill the slot with their "Today" menu); and the depth dial (`DepthDial`). No search field and no Pause until there is something to search (M2) and something to pause (M3). The system's own title and sidebar button are removed, and the system's glass behind each item is turned off (`sharedBackgroundVisibility(.hidden)`). The hairline is the content area's own, in `line`, drawn over its first point, so the content starts 52 pt down as the frame's does; the system's titlebar separator is off.
- **The depth dial.** `Depth` is 1×, 4× and 16× (`glance`, `detail`, `inspect`), its raw value the multiple and the number of cells in its glyph. The dial is the design system's segmented control (`SightSegmentedControl`, `.seg`): a `surface-2` well with a `line-strong` border, 34 pt tall; 28 pt segments; the selected one in `accent-soft` with an inset `accent` line; glyphs in `ink-3`, the selected in `accent`; labels in `ink-2`, the selected in `ink`. The glyphs are 11 pt squares of 1, 4 or 16 cells with 1 pt between (`DepthGlyph`). System offers all three depths (a lead's ruling: B17 puts the PID on process rows at 16×). `deepen()` and `shallow()` act on the current section within the depths it offers; M2-11 binds Command-+ and Command-− to them. The section's depth reaches its content as `\.sightDepth`.
- **The content area.** Right of the sidebar and under the toolbar, solid `surface-0` (`WindowContentArea`). The app passes each section's content (`MainWindowView(state:subtitle:detail:)`); a section applies `WindowLayout.contentInsets` (20 above and below, 24 at the sides) itself, or runs to the edges as B10 does. Until pull requests D and E, System's content is `SectionPlaceholder`, which draws nothing and says nothing.
- **Demo mode.** The window's subtitle reads "Demo mode: sample data, not this Mac" (copy guide §5: a notice wherever sample data could be taken for the person's own; a lead's ruling). The app passes it in (`StatusItemText.demoModeNotice`); live, there is no subtitle.

### 7.2 For the screens that come next

What pull requests D and E (B16, B17), C (the feed) and the M2 sections use:

| Type | Use |
|---|---|
| `MainWindowState` | `section`, `depth`, `depth(of:)`, `setDepth(_:)`, `deepen()`, `shallow()`; `systemRange` (shared by B16 and B17); `systemRoute`, `showCPUDetail()` (the CPU panel, and Glance's "Open System"), `goBack()`; `title`, `backPage`; `prepareForOpening()` |
| `MainWindowView(state:subtitle:detail:)` | The app passes a section's content in `detail`; it is laid out from the top left and fills the area |
| `MainSection` | The ordered sections; flip `isBuilt` to add one to the sidebar; `depths`; `hasSystemRange` |
| `SystemRange`, `SystemRoute` | The range's `seconds`, `shown` and `spoken`; the overview or the CPU detail |
| `Depth`, `\.sightDepth` | What a view shows at 4× and 16× |
| `WindowLayout` | `contentInsets`; `contentWidth(window:)` (924 at 1180, 704 at 960: D's columns are worked out from it); `detailSize(window:)`; `firstSize`, `minimumSize`, `sidebarWidth`, `toolbarHeight` |
| `SectionPlaceholder` | A built section's area until its screen arrives |
| `WindowPresence` | A window that later makes Sight a regular app (Settings, onboarding) adds a case |

### 7.3 Sizes that are not tokens

In `WindowLayout`, each with its source:

| Value | Source |
|---|---|
| Window 1180 × 760 first, 960 × 600 at least | screen-spec B; the height is a proposal (§7.1) |
| Toolbar 52, its hairline included | `.tbar` |
| Sidebar row 30, symbol box 16 | `.nav`, `svg.ic` |
| Segmented control 34, segment 28 (`size-hit`), inset 2 (`space-0.5`), corners 8 and 6 (8 − 2) | `.seg`; the concentric rule (`design-outcome.md` §4) |
| Depth glyph 11, cells 11, 5 or 2 with 1 between | `.m1`, `.m4`, `.m16.dg` |

### 7.4 Accessibility

- The sidebar is a native list named "Sections"; VoiceOver reads "System, selected" and the arrow keys move between rows. The symbol is hidden; a row reads its name.
- The dial reads as a native segmented control named "Depth", with the segments "Glance", "Detail" and "Inspect" and artboard 00's help tags ("Glance. Sentences.", "Detail. Rows.", "Inspect. The instrument.") on hover and as hints. The range control reads as one named "Range for every chart", with "1 hour", "24 hours", "7 days" and "30 days". Each segment is a button, so Tab reaches it under full keyboard access and Space chooses it.
- The title reads as one heading, with the subtitle after it. The back button reads "Back to System" and answers Command-[.
- Every word is in `WindowText` and every spoken element is built by `WindowSpoken`, pinned word for word by `WindowTextTests`; the key is pinned as `WindowKeys.back`. Whether each view attaches its words, and Tab's order, are for the accessibility pass (M1-17).
- Nothing animates.

### 7.5 Checked against the frames

As §5, without launching the app. A render cannot draw the split view, the sidebar's glass or the system's toolbar, so the parts are checked on their own, at 2×, laid out at 2× so a rectangle and the pixels sampled from it agree:

- **Geometry** (`WindowGeometryTests`), in light and dark, with Increase Contrast and without: the dial's and the range control's well and segments; each segment's glyph, label and padding; a sidebar row's height, symbol and name; the content area at 972 × 708 (the first size) and 752 × 548 (the minimum), its hairline and the content's insets (924 and 704 wide); and the toolbar's items laid out in the frames' order on a strip as wide as the detail area (`WindowPreviewContent.toolbar`, a picture of the items, not of the toolbar).
- **Fills** (`WindowFillTests`), in light and dark: the well, its border and the gaps between segments; the selected segment's fill and inset line, and none on the others; each glyph's color, its cells and gaps; each label's color; a sidebar row's fill, symbol and name selected and not; the selected row's inset line with Increase Contrast; that every section's symbol draws; the title in `ink`, the subtitle in `ink-2` and the back button's chevron in `ink` on the toolbar's `surface-0`; the content area's surface and hairline at both sizes.
- **References** (`WindowReferenceTests`): the dial, the range control, the sidebar rows (and with Increase Contrast), the content area at both sizes, and the toolbar's items on System's overview and on the CPU detail in demo mode, in light and dark, for the lead to compare with the frames 00, B16, B17 and X2.

Each check was seen to fail on a broken rule, with no survivor: a step past 16×, one depth for every section, the CPU detail resetting the range, the window reopening inside the CPU detail, a section not built selectable, Now built, a minimum of 900, the range control's name, segment padding 10, a glyph 6 from its label, no inset line on the selected segment, the well in `surface-3`, glyphs in `ink-2`, the 16× glyph without gaps, no Increase Contrast line on the selected row, the selected row in `surface-3`, a misspelt symbol, a row's padding 10, content insets of 20 at the sides, no hairline, the subtitle in `ink-3` (at first caught only by the pixel layer, which skips on other releases; a fill check now catches it too), the Dock icon kept after the last window closes, a policy reported on every event, Glance left open as the window opens, and the menu item's words.

### 7.6 Where the build departs from the frames

For design to look at and object to:

- **Only System in the sidebar**, where the frames list seven sections and a Scopes count; each section and the count arrive with their tickets.
- **No search field and no Pause** in the toolbar until each has something to do (M2, M3).
- **30 d beside 1 h, 24 h and 7 d**: PRD VIT-8 asks for it (a lead's ruling).
- **A segment's padding across is 8 (`space-2`), not the CSS's 10, and its glyph sits 4 (`space-1`) from its label, not 6**: both off the spacing scale. A sidebar row's padding is 8, not 10; the toolbar's items are 8 apart where the system lays them out, not 10.
- **The title is Sight's own, in `heading`, with the demo notice under it in `caption`.** The window's title and subtitle carry the same words but are not drawn: the system draws them in its own type.
- **The toolbar's height and spacing, the sidebar's width inside the window's edge and its rows' spacing, are the system's**, where the frames fix 52, 2 and 10.
- **The window's outline with Increase Contrast is the system's own edge**, where the rule asks for a 1 pt `line-strong` outline: the window's frame is drawn by the system.
- **The glyph sits on a half point** (centered on the 34 pt control), sharp at 2× and not on a 1× display.

### 7.7 If the toolbar bridging fails

The bridged toolbar is a **Verify** item that only launching the app can settle. The toolbar's contents do not depend on how they are hosted: `WindowBackButton`, `WindowTitle`, `SystemRangeControl` and `DepthDial` are SwiftUI views that take a binding or a closure, and `MainWindowToolbar` only places them. If bridging fails on macOS 26 or 27, `MainWindowController` drops `.toolbars` from the bridging options and gives the window an `NSToolbar` whose delegate makes one `NSToolbarItem` per view, each holding the view in an `NSHostingView` bound to the same `MainWindowState` (the back button and range control added and removed as the state's route and section change). `MainWindowView` then leaves out its `.toolbar` content, one flag, so the items are not placed twice. Nothing in the item views changes.

Checked on a running build on 10 December 2026 (macOS 27.2, dark appearance, demo mode): bridging works, the toolbar is solid with one hairline under it, and the range control and the depth dial respond. The first build placed both controls against the title, touching it and each other, because on macOS a primary action sits at the toolbar's leading edge; `MainWindowToolbar` now puts a flexible spacer before them and a fixed one between them, which takes them to the trailing edge as the frames draw. Rendering the views in a test cannot show where a bridged toolbar puts its items, so this placement is checked by looking at the window.

### 7.8 Verify

With a person at a Mac, live and with `--demo` (for M1-17 where not before):

- The window opens from the status item's menu, from Glance's footer (Glance closes, the window becomes key and Sight active, though Glance's panel is non-activating) and from opening the app again in Finder; it never opens at launch.
- The Dock icon, Command-Tab and the menu bar appear while the window is open and go when it closes, and Sight stops being the active app; the menu bar has no Settings item and Command-, opens nothing.
- Command-W closes the window and Sight keeps running in the menu bar; Command-Q quits with the window open.
- The toolbar is bridged: the items stand in the toolbar in the frames' order, on solid `surface-0`, with no glass behind them, no system title and no sidebar button; the back button appears on the CPU detail and answers Command-[; the toolbar is 52 pt and the hairline under it is `line`, with no second separator.
- The title and subtitle are the window's own as well (the Window menu, VoiceOver), and in demo mode the subtitle reads the notice.
- The sidebar: its glass and its contrast at both ends of the system's glass setting (X2; design-outcome §7, engineering question 3), opaque `surface-0` with Increase Contrast and with Reduce Transparency; whether the system's own selection highlight shows around a row's `accent-soft`; "System, selected" in VoiceOver; the arrow keys.
- The frame is kept and restored, on one display and after a display is removed; a first open on a small screen fits it; the window cannot be made smaller than 960 × 600.
- Full keyboard access: Tab reaches every segment and Space chooses it; "Open 16x Sight" takes focus when Glance opens.
- VoiceOver reads the dial as "Depth" with "Glance", "Detail" and "Inspect" and their help, and the range control as "Range for every chart".
- What closing releases: memory with the window closed, after opening and closing it, against never opening it (NFR-2, M1-17).

To open the window in demo mode, from the repository root: `xcodegen generate`, then `xcodebuild -project Sight.xcodeproj -scheme Sight -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/DerivedData build`, then `open ".build/DerivedData/Build/Products/Debug/16x Sight.app" --args --demo`. Then right-click the meter in the menu bar and choose "Open 16x Sight", or click it and press "Open 16x Sight" in Glance.

## 8. Chart history and the shared range (M1-13)

What the System section's charts are given, worked out before any chart is drawn: the range every chart in the section shares, the series each takes from the metrics store and the sampler, what a chart says about the history it cannot draw, and how its lines are thinned for drawing. The range, the note, the thinning and the legend key are in `SightUI` (`Vitals/`); turning history into a series is `HistorySeries` in `SightPresentation` (`History/`), because only that package may see the sampler's and the store's types (`architecture.md` §3). All of it is pure: "now" is passed in, nothing reads a clock, logs or touches a file.

### 8.1 The range

`ChartRange` is 1 h, 24 h, 7 d or 30 d (PRD VIT-8; the frames draw three, the PRD outranks them). A range is a length of time, not a stretch of the calendar: its window is exactly 3,600, 86,400, 604,800 or 2,592,000 seconds ending now, so across a change of clock a day is still 24 hours and its labels show the clock as it was ("11:00 AM", then "6:00 AM" after the clocks go forward). The control shows "1 h", "24 h", "7 d", "30 d" and reads "1 hour", "24 hours", "7 days", "30 days"; a chart's title is "Last hour", "Last 24 hours", "Last 7 days" or "Last 30 days", read after the chart's name in lowercase. Under a chart are five time labels evenly spaced from the window's start to "now": clock times for an hour and a day, the day for a week and thirty days ("Dec 3", "Yesterday", with the year when it is not this year), as copy guide §7 has them. The words are the M1-13 plan's proposals (§9), accepted for the copy guide.

### 8.2 Which tier each range reads

| Range | From the store | The sampler's tail |
|---|---|---|
| 1 h | Minutes, only for the part of the hour before the sampler's own readings begin (after a launch); nothing when they reach the window's start | Each reading, as read, with its gaps |
| 24 h | Minutes: the window and one bucket before it, 1,441 or 1,442 buckets | Put into minutes |
| 7 d | Quarter hours, 673 or 674 | Put into quarter hours |
| 30 d | Quarter hours, 2,881 or 2,882 | Put into quarter hours |

`HistorySeries.request(for:now:tails:)` says what to ask for, or nothing at 1 h when every tail reaches back to the window's start (its first reading no later than one read at the source's slowest interval, plus `VitalSeries.holdSlack`, after it). Every request fits one read (10,000 buckets). `read(_:of:using:)` asks again at the next coarser tier (minutes, quarter hours, hours) while the store refuses the range as too large; a refusal at every tier, a failed read, or a metric the store left out is `StoredHistory.readFailed`, and a store that is not open is `.unavailable`. The series follows the tier the history came back at, so a day read in quarter hours takes the tail in quarter hours too.

One deviation from the plan: the plan read nothing from the store at 1 h. Right after a launch the sampler's hour is shorter than an hour, and the 24-hour chart would show the time before the launch while the hour did not; so the hour reads the store's minutes for that part only.

### 8.3 From buckets to points

- **A bucket with a summary** is a known point at its midpoint, its `average`. An average that is not a number is unknown.
- **An unknown bucket** is an unknown point, so the line breaks there. It is never a value and never zero.
- **A bucket in which no read was due** makes no point, and the line joins across it (`store.md` §5).
- **A bucket still being recorded** (the store's quarter hour in progress) is drawn no later than where the store's record ends.
- **The store's gaps are not drawn.** The buckets already break the line where nothing was known, and a gap starting in a bucket whose point sits at its midpoint could be taken as ended by that point. A gap shorter than a bucket inside a bucket the store holds as known does not break the line: at that tier, the bucket is known.
- **The sampler's tail** covers what the store has not recorded yet: the first fifteen minutes after a start, when the store writes nothing (`store.md` §7), and the minute or two each pull lags. It takes over from the first bucket it covers whole; before that, the store's buckets are used. At 1 h it is drawn as read, with its own gaps. At longer ranges it is put into buckets as the store would (`TailBuckets`): a minute is the mean of its known readings; it is unknown when it was read and nothing known came, or a gap overlaps it; it had no read due when it lies between two reads less than twice the source's slowest interval apart with no gap between or touching them (`HistoryTail.slowestInterval`, from the source's `SamplingRule`), and is unknown otherwise; a minute after the newest reading is not due yet and makes nothing. A quarter hour is the mean of its known minutes' means. A whole bucket is drawn at its midpoint; **the newest bucket with a known reading is drawn at its newest reading**, so nothing is dated after now and the line reaches now while that reading is recent.
- **At 1 h after a launch**, between the store's last minute and the sampler's first reading nothing was read, and the line breaks there.
- **Nothing is dated after now.** Every point is at or before now; a stored bucket that would sit after now is drawn at now, and a reading dated after now is left out.
- **The hold.** The series carries the source's read interval, so its newest point is held to now only while that reading is recent, as a sparkline's is (§2). A newest reading that gave nothing and a gap still open are kept in the series, so nothing is held across them.
- **History younger than the range** starts where it begins: buckets before the first one that holds a record are left out, so nothing is drawn to its left, and the note says where it begins.
- **No store** (it did not open, or demo mode has no history yet): the chart shows the sampler's tail at its right-hand end and the note says so.

Proved by `HistorySeriesTests` (each kind of bucket and their orders, the tail stitched on, a slow source, a gap that starts inside a bucket, a gap that touches a read, history younger than the range, the store missing or failing, the clock set back), `HistoryRequestTests` (tiers, requests and the fall-back) and `HistoryPropertyTests`, which checks three rules over 150 seeded random stores and tails at each range: no point is dated after now; no known point comes from anything unknown; a drawn line never joins across a bucket the store holds as unknown where the sampler has nothing, across a bucket of the tail in which nothing known was read and a gap or a reading that gave nothing says why, across a gap or a reading that gave nothing in the hour, or across the time between the store and a late sampler, and is never held across a reading that gave nothing or an open gap.

### 8.4 What a chart says about what it cannot draw

`ChartNote` comes with each series:

- **Where the record begins**, when that is inside the window: "Recorded since 9:14 AM" today, "Recorded since yesterday", "Recorded since Dec 9".
- **History that could not be had**, at 24 h and longer when the window reaches back past the sampler's hour: "Sight couldn't open its history, so only the last hour is shown." (no store, or demo mode before it has history) or "Sight couldn't read its history, so only the last hour is shown." This takes the caption's place over "Recorded since".
- **The breaks in the line**, each a stretch in which nothing known was read between the record's start and the next thing known, at bucket edges for buckets and at the readings' times for the hour; a stretch of buckets in which no read was due is not a break. The view shows "A break in a line is a time when nothing was read." once under the grid while any chart in view has a break, and VoiceOver reads the breaks after a chart's values: "No readings from 1:10 AM to 6:55 AM.", "No readings from yesterday at 11:10 PM to 6:55 AM.", "No readings since 9:55 AM." for one that lasts until now. Only the three newest are read with their times; the ones before them are counted first ("2 earlier breaks."), so a week with a break every night is not read out night by night.

These words are proposals for the copy guide, with the plan's; "No readings since …", "Sight couldn't read its history …" and the count of earlier breaks are new here.

### 8.5 Thinning for drawing

`ChartDecimation` keeps, for each line in each pixel column, at most its first, lowest, highest and last reading, in time order; where readings tie for the lowest or highest, the first of them. A line drawn through those covers the same pixels as one drawn through every reading, so the chart looks the same at that width. Lines are thinned one by one, so a break is never joined, and a lone reading stays a dot. A time outside the window falls in the column at its nearer edge, so the value held at now is in the last column. `ChartDecimationTests` checks table cases and, at every width from 1 to 2,000 columns on seeded random lines, that each line keeps its ends, that no reading is made up or moved, and that each column keeps at most four readings with the data's first, lowest, highest and last.

### 8.6 The dropdowns' three chart points, and the cost

- **(a) A top in binary units.** A chart's top that rounds up to 1,000 of a unit of 1,024 is now one of the next unit, as the formatter writes it: a top of 1,000 MiB was labeled "1.0 GB" but drawn 2.4 percent short of a gigabyte (peaks from 720 to 900 MiB). Tested at 900, 1,000 and 1,023 MiB, and over a sweep of sizes in both bases (`ChartScaleTests`).
- **(b) A legend key for a line that cannot be drawn** (`ChartKeyState`). Unavailable: the key keeps its name, draws no sample of the line and is followed by "unavailable" (`caption`, `ink-3`); VoiceOver reads only the source's cause ("Sent, not available on this Mac"). Not read yet (not answered, or no reading at or before now): a normal key, read "Sent, not read yet"; the chart has no line yet.
- **(c) `capabilities(of:)` returning `nil` for two things** is the feed's (pull request C): `VitalsWiring` publishes the provider's list of sources, so a source not in it has no panel, and one in it with `nil` is not answered yet.

**Cost.** Measured on 10 December 2026 on one Mac (Apple silicon, macOS 27.2, release build), each figure the median of 15 rounds of 40 runs, in two passes:

| Work | Median, two passes |
|---|---|
| 30 d: 2,882 quarter hours and an hour of one-second readings into a series | 0.46, 0.44 ms |
| 24 h: 1,442 minutes and the same hour into a series | 0.33, 0.30 ms |
| 1 h: the hour into a series | 0.37, 0.35 ms, of which putting the points in order in `VitalSeries` 0.12, 0.11 ms |
| The hour's lines (`VitalMetric.lines(in:)`, 3,547 readings), then thinned to 550 columns | 0.18, 0.17 ms, of which thinning 0.030, 0.031 ms; 1,153 readings kept |
| 30 d: the series' lines (2,840 points), then thinned to 550 columns | 0.13, 0.14 ms |

Against the plan's estimate of 0.1 to 0.3 percent of a core for drawing five charts of about 550 points once a second: B16 has seven lines (CPU, memory, two of network, two of disk, battery). Their lines, thinned, once a second cost about 1.3 ms a second, **0.13 percent of a core**, before SwiftUI strokes them (at most about 2,200 points a line, not measured here). Working out every series again each second would add about 2.1 to 3.2 ms a second, another 0.2 to 0.3 percent, which would put the drawing at or past the top of the estimate. So the feed should not: at 1 h, when the sampler covers the hour, the chart's series is the tail itself and the note can be worked out once a minute; at the longer ranges a series changes visibly only when the store is read again (once a minute, plan §2), since one column is 157 seconds at 24 h. To reproduce (seconds): `SIGHT_MEASURE=history swift test -c release -Xswiftc -enable-testing --package-path Packages/SightPresentation --filter HistoryCostTests`.
