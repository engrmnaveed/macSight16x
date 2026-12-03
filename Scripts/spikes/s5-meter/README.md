# s5-meter

The prototype for spike S5, "the menu bar meter". It draws the 16-cell meter natively, with AppKit and Core Graphics, from fake data, in every state of artboard A1. It answers two questions: does the meter read at true size in the menu bar, and what does redrawing it cost?

The findings are in [`docs/engineering/spikes/S5-meter.md`](../../../docs/engineering/spikes/S5-meter.md). This is a throwaway tool for that report. It is not product code and nothing in the app depends on it. Colors and sizes are copied by hand from `tokens.json`, each with a comment naming its token, because the generated tokens do not exist yet.

## Build

It is its own Swift package with no dependencies.

```
cd Scripts/spikes/s5-meter
swift build -c release
BIN="$(swift build -c release --show-bin-path)/s5-meter"
```

If Xcode is installed but is not the selected developer directory, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of the `swift` commands. Do not use `sudo` for anything here.

## Commands

| Command | What it does | Time |
|---|---|---|
| `render --out DIR` | Writes PNGs of every A1 state at 1× and 2× over light, dark and tinted bars, enlarged pixel sheets, and the proposed alternatives. Prints a contrast table | under 2 s |
| `live [options]` | Shows one real status item, redraws it on a timer, then quits and prints its own CPU time, wakeups and energy from `proc_pid_rusage` | 3 s plus `--seconds` |
| `live --all [--style S] [--proposed]` | Shows every A1 state as its own status item, side by side and still, for screenshots | `--seconds` |
| `./run-cost.sh [SECONDS]` | The cost matrix in the report: 16 live runs one after another | about 17 min at 60 s |

`live` options: `--style template|colored|hybrid` (default `template`), `--interval 0|1|5` (0 means no redraw, the baseline), `--seconds N` (default 60, at most 110), `--state NAME|cycle` (one A1 state, or each for 8 s), `--vary` (new fake levels on every redraw), `--fade` (a 200 ms cross-fade in 6 frames), `--text` (value text as the button title), `--cache` (reuse one image object per drawing), `--skip-unchanged` (leave the item alone when nothing changed), `--label-every-redraw` (set the accessibility label on every redraw, not only when it changes), `--proposed` (the alternatives proposed in the report). Run `"$BIN"` with no command for the full usage.

The three styles:

- `template`: one template image. The system colors it, so the signal shows as a shape in the bar's own color.
- `colored`: one ordinary image. Cells in the label color of the bar's appearance, the signal in its status color.
- `hybrid`: a template image for the cells, plus a colored image of the signal in a subview of the status item button.

## What it does and does not do

- **An ordinary status item.** It installs nothing, changes no setting and asks for no permission. Every live run removes its item and quits by itself within two minutes.
- **No screen capture.** It never reads the screen or other apps' windows. Screenshots of the real bar are a step for a person; the report says how.
- **Measures only itself.** CPU time and energy come from `getrusage` and `proc_pid_rusage` for its own process. `run-cost.sh` also reads the total CPU time of WindowServer and ControlCenter with `ps`, which needs no privilege.
- **No network use.**
