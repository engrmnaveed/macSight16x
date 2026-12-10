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
| `GlanceStatus` | the status sentence and its optional second line, as text | composed outside `SightUI` by `GlanceStatusText` (`SightExplain`, from the copy guide's §4 patterns); the previews pass the copy guide's samples |
| `GlanceVitalsTile`, `GlanceVitalsModel` | the tiles, and "now" | the app picks the tiles: battery, or disk on a Mac without one. The disk tile takes free space in bytes and, for its line, free space as a share of the disk; free is `disk.space.available`, the figure Finder shows (`vitals/disk.md` §3) |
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
- A tile becomes a button only when it has somewhere to go (the dropdowns, M1-12), so no tile is a button that does nothing. The mode control and "Pause agents" (M3) are slots only: nothing that does nothing is visible in the M1 popover.
- The Glance header reads as one heading: the sentence and its second line. The meter beside it is hidden from VoiceOver, because the sentence says what it shows.
- The first-run block is a named region, "Network visibility", with its title as a heading.
- A dropdown's header reads as one heading: the metric's name, then its value and second line ("Memory", "61%, 15 gigabytes used of 24 gigabytes"). A chart is one element: its name and span ("CPU, last hour"), then each series' value and highest point. The per-core bars, the user and system bar and the bar of installed memory are one element each, with every part in words. The load averages are one element, "Load average" with each value and its span; the label beside them is hidden, as the uptime's is, so it is not read twice. The pressure reads "Pressure, not reported yet" until the system first reports a level. A top user's row reads its name, then its figure and what its bar is a share of; its chevron is a button of its own ("Show the processes behind Xcode"). What a list covers is a row and an element a line ("Covers, Your processes"; "Could not be read, 214"). The bars beside a number are hidden, and "Not in this list" carries its explanation as a hint. The back button reads "Back" and answers Command-[. Every fixed word is in copy guide §5.
- **Where the spoken text is put together.** Every label, value and hint a dropdown composes from more than one piece is built by a function in `DropdownSpoken` (and the headers' second lines by `CPUDropdown.detail(_:)` and `MemoryDropdown.detail(_:)`), which the views attach and `DropdownSpokenTests` pins word for word. Whether each view attaches the right one needs an accessibility harness, which is M1-17's.
- Increase Contrast: colors follow the asset catalog, unlit meter cells included (40 percent); quiet buttons gain an outline and sparklines take `stroke-sparkline-contrast`. How each is tested: the outline and the stroke width through Sight's own switch (`sightIncreasedContrast`), which a test can set, by the fill tests (§5.1); the colors by `ColorSetTests`, which checks each color set's high-contrast variants against `tokens.json`, because the compiled catalog gives them only to an app running with the setting on.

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
- **What can still come from the Mac**: the macOS release and its fonts (hence the skip); the asset catalog's Increase Contrast variants, which follow the system's setting if it reaches the test process; the font smoothing setting; Reduce Motion, Reduce Transparency, Differentiate Without Color and Invert Colors, which SwiftUI does not let a view set (these views read none of them); and the preferred languages, once `SightUI` has a localization other than the base.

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
- **The glass rim, its radius and shadow** belong to the popover window (M1-10). This view is the solid content inside it.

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
- **Attention.** CPU, memory and network are watched, read every second, while the meter can be seen, and nothing is watched while the displays sleep or the person's session is switched out (`MeterVisibility`, from the workspace's notifications). Meanwhile the picture is still worked out, so damping and the network peak stay current, but the item is not touched; once the meter can be seen, the latest picture is shown, once (spike S5 §6.7). What the app is not told counts as seen: the item hidden behind others in a full menu bar, or turned off in System Settings. **Verify** whether the status item's window reports that through its occlusion state (S5 §6.7); it is not used until then.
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

**Verify** with a person at a Mac (for M1-17): that the drawing handler runs again at each display's scale and when Increase Contrast changes; that a right-click and a Control-click open the menu under the item, highlighted, and a plain click does nothing visible; that VoiceOver reads the label and offers both actions; that the item is left alone while the displays sleep and shows the latest picture when they wake; the bar's thickness of 22 pt; whether the status item's window reports being hidden; and that quitting closes the store within two seconds.
