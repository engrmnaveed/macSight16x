# Views: input model, rules, and checking a view against its frame

How the interface in `Packages/SightUI` takes its data, the rules its views keep, and how a view is checked against its Claude Design frame. Written with M1-11 (Glance, vitals regions: A3, A5), the first screen ticket. Later screen tickets follow it and add to it.

## 1. The input model

`SightUI` may import only SwiftUI and `SightCore` (`architecture.md` §3), so a view never sees the sampler. The app maps the sampler's output into plain `Sendable` value types, and every vitals screen takes the same ones: the Glance strip (M1-11), the metric dropdowns (M1-12) and the System section (M1-13).

| Type | Holds | From the sampler |
|---|---|---|
| `VitalPoint` | a time and an `Observed<Double>` | `MetricPoint`, field for field |
| `VitalSeries` | points and `ObservationGap`s, both put in time order | `points(of:since:)` and `gaps(of:since:)`, from a little before the window so a slow source still draws from the left edge |
| `VitalAvailability` | not answered yet, unavailable, available | `capabilities(of:)`: `nil` is not answered yet |
| `VitalUnit` | fraction, bytes per second, bytes | the metric's name |
| `VitalMetric` | unit, availability, series | |
| `VitalReadingState` | not read yet, unavailable, no reading (with the gap's reason), a value | derived from the metric, never stored |
| `VitalReadout` | what is drawn, what VoiceOver says, the trend | derived, with the formatter |
| `MeterPicture` | four row levels from 0 to 4 | M1-10 quantizes values into levels, with damping (spike S5 §6) |
| `GlanceStatus`, `GlanceVitalsTile`, `GlanceVitalsModel` | the Glance sentence, its tiles, and "now" | the app picks the tiles: battery, or disk on a Mac without one |

"Now" is passed in, never read from a clock in a view, so a preview, a test or demo mode shows exactly one moment.

## 2. Rules the views keep

- **Unknown is never zero.** Not read yet, unavailable, no reading, and a value that cannot be right each have their own look and words (copy guide §5, "A vital without a value"). Each takes the value's line, so a tile does not move when its state changes.
- **A line breaks at a gap or an unknown reading.** Two neighboring points are joined only when both are known, finite and not negative, and no gap starts strictly between them. The first point at or after a gap's start ends the gap there (`architecture.md` §6.3), so a gap a point has already ended breaks nothing after it. A series is inside a gap now when a gap started after its newest point.
- **Nothing is drawn where there is no data**: no baseline, no zero. A lone reading between two breaks is a dot.
- **Scales are honest.** A fraction is drawn from 0 to 100 percent, fixed, so a CPU at 23 percent sits low and small changes stay small. A rate is drawn from zero to the larger of the window's peak and 100 KB/s (`SparklineScale.rateFloor`), so idle traffic stays near the bottom. Series drawn together share one scale: received and sent compare.
- **Trend is what the line shows.** The mean height of the last third of the window against the first third, on the line's own scale; a tenth of the height or more is rising or falling, less is steady, and with no reading in either third there is no trend yet. A VoiceOver user hears what a sighted person sees, and there is no second set of thresholds to keep in step.
- **Numbers go through `SightFormatter`.** `byteRateQuantity`, `byteSizeQuantity` and `memorySizeQuantity` give the number and the unit apart, with the unit in words for VoiceOver, from the same code as the one-string forms, so the text is identical.
- **Observed text** (a volume or interface name, later a process or host) is shown with `Text(verbatim:)` only: never formatted into a string that is then interpreted, never used as a key, a path or a pattern (CLAUDE.md, hard rule 4).
- **Nothing animates.** Values and lines change in place, so Reduce Motion has nothing to turn off. A view that adds motion later checks `accessibilityReduceMotion` and cuts instead.

## 3. Accessibility

- A vitals tile is one element. VoiceOver reads its label ("CPU"), then its value and trend ("23%, steady"). The network tile reads both directions in words ("Received, 4.2 megabytes per second, rising. Sent, 310 kilobytes per second, steady."), or a shared state once ("not read yet"). The arrows are drawn and never read.
- A tile becomes a button only when it has somewhere to go (the dropdowns, M1-12), so no tile is a button that does nothing.
- The Glance header reads as one heading: the sentence and its second line. The meter beside it is hidden from VoiceOver, because the sentence says what it shows.
- The first-run block is a named region, "Network visibility", with its title as a heading.
- Increase Contrast: colors follow the asset catalog; quiet buttons gain an outline and sparklines a 1.75 pt stroke (`tokens.json`, `increaseContrast.rules`).

## 4. Sizes that are not tokens

Colors, type, spacing and radius come from the generated tokens. A few sizes in the frames are facts of one screen rather than design-system values; each lives in one named place and cites its source.

| Where | Value | Source |
|---|---|---|
| `GlanceLayout` | header 56, strip 76, footer 44; tile padding across 10; sparkline 16, 12 in the network tile; network lines 16; first-run spacing 6; placeholder block 36 × 10 | frames A3, A5, F1; `screen-spec.md` A3 |
| `GlanceLayout.rim`, `contentWidth`, `contentRadius` | 6, 348, 10 | `design-outcome.md` §3 and §4 (derived) |
| `MeterView.BarGlyph` | cell 3, gap 1, inset 0.5, times a multiple | the usage of `size-bar-glyph` |
| `Sparkline.Stroke` | 1.25, 1.75 with Increase Contrast, dash 3 and 2 | `tokens.json` `increaseContrast.rules`, `sight.css` `.spk` |
| `SightButtonStyle` | label weight 500 | `sight.css` `.btn`; no type style has it |

Letter spacing on `stat` (−0.01 em in `sight.css`) is not in `tokens.json` and is not applied; SF Pro's own tracking for its size applies.

## 5. Checking a view against its frame

The frames are HTML and are never ported, so the check compares the native view with numbers read off the frame and with an image a person has compared with the frame. Both run in `swift test` for `SightUI`, with no dependency.

### 5.1 Geometry, exact, everywhere

Parts of a view report where they were laid out with `frameProbe(_:)`, which does nothing unless a test turns on `frameProbesEnabled`. A test renders the preview with `ImageRenderer`, collects the rectangles, and compares them with the frame's numbers (`GlanceGeometryTests`): the content width, each region's height, the four equal tiles, each tile's insets, label, value and sparkline. Sizes the frame fixes are checked to half a point; sizes that text sets, to a point. Font rendering does not change these numbers, so the check holds on any Mac and in CI.

To add a screen: give its regions and key parts a probe name, write the numbers from the frame into a test, and say in the test's comment where each comes from.

### 5.2 Pixels, with a tolerance

`ReferenceImages` renders each preview at 2×, in light and dark, and compares it with `Packages/SightUI/Tests/SightUITests/References/<view>-<theme>.png`. `References/recorded.json` says which macOS release drew them.

- **Recording.** `SIGHT_RECORD_REFERENCES=1 swift test --package-path Packages/SightUI` writes the images and fails on purpose, so a recording never passes unseen. The pull request shows the images, and the reviewer compares each with its frame on the canvas: this is the step that checks the view against the frame by eye. The images hold only their size and color space, nothing about the Mac that drew them.
- **Comparing.** A pixel differs when any channel differs by more than 8 of 255. A comparison fails when more than 0.5 percent of the pixels differ. A failed comparison writes the image it drew and a difference image (red where pixels differ) to `Packages/SightUI/.build/frame-checks/`.
- **Another macOS release.** Text is drawn by the system, and glyph rasterization moves a few pixels at every text edge between releases. On a release other than the one in `recorded.json`, a difference is recorded as a known issue, neither a pass nor a failure, and the geometry checks still run. A contributor on another release records again, and the reviewer sees the new images in the diff.
- **Rendering is deterministic** on one Mac: drawing the same view twice gives the same pixels (tested).

### 5.3 Alternatives not taken

- **swift-snapshot-testing.** A dependency, and its core is the same render and compare.
- **Rendering the HTML frames with WebKit and comparing with them.** The product never ports HTML, and WebKit's text, borders and glass differ by design.
- **Screenshots of the running app with XCUITest.** Needs the app target and window server access, is slow, and belongs to the tickets that present the views.
- **Exact pixel equality.** Breaks on any point release.
- **Perceptual hashes.** Blind to a one-pixel line or a wrong token.
- **Masking text as blocks.** Survives font changes, but adds a test-only path through every text view, and still moves when a font's advance widths change.

## 6. Where the build departs from the frames (M1-11)

- **The network tile is 2 pt taller than its frame's 76.** Two 16 pt lines, a 12 pt sparkline, a 12 pt label and three 2 pt gaps make 62 pt in a 60 pt box. The browser keeps the tile at 76 and lets the content run into the bottom padding; the build does the same.
- **"Unavailable", not "Not available".** "Not available" in `caption` is 68 pt wide and a tile has 66.
- **The F1 offline frame shows "↓ 0 KB/s"**; the formatter follows copy guide §7 and writes "0 bytes/s".
- **The disk tile** (a Mac without a battery) is not drawn in any frame. The build shows the free space with the number in `stat` and the unit in `micro`.
- **The mode pill and "Pause agents"** are controls of M3. Glance takes them as optional parts; the A3 preview shows a stand-in pill.
- **The glass rim, its radius and shadow** belong to the popover window (M1-10). This view is the solid content inside it.
