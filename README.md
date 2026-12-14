# Mallorca

<p align="center">
  <img src="assets/icon/mallorca.png" width="280" alt="Mallorca ASCII logo with a palm tree, sun, and waves">
</p>

Mallorca is a native [Odin](https://odin-lang.org/) port of
[Orca](https://github.com/hundredrabbits/Orca), the esoteric livecoding
sequencer. Edit a grid of characters and play it through a MIDI synth.

To jam with others, [open a room](#quickstart-hosting-and-joining-a-room)
for native peers or browser players.

Open the [code walkthrough](docs/walkthrough.html) locally in a browser to
follow a cell edit through the VM to MIDI output. Use the arrow keys to move
between slides and press `N` for presenter notes.

> [!WARNING]
> Mallorca is pre-release software. Test your setup before a live performance.
> Report reproducible problems in the
> [issue tracker](https://github.com/dviramontes/mallorca/issues).

## Features

- Load, edit, and save rectangular `.orca` text grids
- Run or single-step the Orca simulation at four frames per beat
- Orca-c-compatible operators, per-cell marks, and event generation
- Live MIDI output via CoreMIDI, with tick-accurate note durations
- Serverless rooms for native peers and a Phoenix relay for browser players
- Hover an operator to read its full name (native and browser)
- Open a complete operator overview with `Cmd/Ctrl+G`
- Visual highlighting for inputs, outputs, locked cells, and haste inputs
- Selection with copy/cut/paste, undo, interactive grid resize, and BPM control
- Headless core package with tests independent of the graphical application
- Bundled monospace font and example patches

The simulation follows
[Orca-c](https://github.com/hundredrabbits/Orca-c) as its semantic reference.
See [PLAN.md](PLAN.md) for architecture notes, implementation decisions, and
the project roadmap.

## Requirements

- macOS for the current implementation
- [Odin dev-2026-12](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12) (`mise install odin`)
- [just](https://github.com/casey/just)
- Rust via `rustup` for the fofoca library, even for solo use
- [Elixir](https://elixir-lang.org/install.html) for the Phoenix relay only

Make sure `odin` and `just` are available on your `PATH`.

## Getting started

Clone the repository and fetch both pinned dependencies before the first run.

```sh
git clone https://github.com/dviramontes/mallorca.git
cd mallorca
just setup
just run examples/a.orca
```

Run without a file or open an empty file to start with a blank 57×25 grid.

```sh
just run
```

## Quickstart: hosting and joining a room

### Native peers

Run `just create-room` and share the printed hash with the other players.
Each peer runs `just join-room <hash>` and plays their own grid.
See the [mesh flags](docs/p2p-protocol.md#7-cli-flag-grammar) for options.

### Browser players

Use the Phoenix relay on a trusted network. One native host runs every
player's grid on a shared clock and sends all MIDI output.

**1. Start the server**

```sh
just server-setup   # once: fetch dependencies and create the SQLite database
just server         # serves http://localhost:4000
```

**2. Start the native host**

Wait for the server to start, then run the following in another terminal.

```sh
just host           # opens the editor window and prints the demo URL
```

A green square means the host is connected. Red means it is offline.
Keep the host running and press `Space` to play.

Press `` ` `` to cycle through the grids or `~` to go back. Other players'
grids are read-only and appear in their own colors.

For a headless host, use `just run "" --net-host --headless`.

**3. Join from a browser**

Open `http://localhost:4000` on the server machine. The development server
accepts local browser connections by default. Each browser receives
an operator name in `MYROOM`. Select your session to edit or another to watch.

The dashboard at `http://localhost:4000/admin` shows all grids.
The default credentials are `admin` / `mallorca`.

## Controls

| Input | Action |
| --- | --- |
| Arrow keys or left-click a cell | Move the cursor, then type to replace the character |
| `Shift` + arrow keys | Extend a rectangular selection |
| Letters, digits, and operator symbols | Write a glyph at the cursor |
| `Backspace`, `Delete`, or `.` | Clear the selection (or the current cell) |
| `Tab` | Toggle insert mode (typing advances the cursor) |
| `<` / `>` | Decrease / increase BPM |
| `Space` | Play or pause |
| `Enter` (hold) | Audition a middle-C MIDI note (checks output/synth routing) |
| `Cmd/Ctrl` + arrow keys | Grow or shrink the grid |
| `Cmd/Ctrl` + `A` | Select the whole grid |
| `Cmd/Ctrl` + `C` / `X` / `V` | Copy / cut / paste the selection |
| `Cmd/Ctrl` + `Z` | Undo the last edit |
| `Cmd/Ctrl` + `+` / `-` | Zoom the grid display in / out (50%–300%) |
| `Cmd/Ctrl` + `F` | Advance one simulation frame |
| `Cmd/Ctrl` + `G` | Toggle the operator overview |
| `Cmd/Ctrl` + `S` | Save the grid |
| `Cmd/Ctrl` + `Q` | Quit |

### Editing

Lowercase operators run on a bang. Hold Shift to enter an uppercase
operator that runs every frame.

Copy, cut, and clear act on the selection or, if none exists, the cursor
cell. Paste starts at the cursor and clips at the grid edges. Undo covers
glyph entry, clear, cut, paste, and resize.

### Saving

Manual saves and five-second autosaves capture the current simulation
state, even during playback. If you opened a file, even an empty one,
Mallorca saves to that path. Otherwise it uses `untitled.orca` in the
working directory.

Successful autosaves are silent. Check the status line for write errors.

### Reading the grid

A green border indicates playback or an audition tone. The status line
shows the file, grid size, cursor position, frame, BPM, playback state,
and `ins` in insert mode.

The lower-right hint follows the mouse, then falls back to the edit cursor.
Amber hints identify arguments and their operator. A letter in an input
cell represents data.

Hover over `:` or `%` to see the MIDI argument order (channel, octave,
note, velocity, length). Hover over each argument for its purpose.
Event hints remain visible between triggers.

## MIDI output

Subscribe to the **mallorca** virtual CoreMIDI source in your DAW or synth.
For software routing, you can use an IAC bus in Audio MIDI Setup.
Hold `Enter` to test the connection with middle C.

The status line shows `midi` when the virtual source is live. If Mallorca
also finds a hardware destination, it sends to the first one and displays
`midi+dev`.

Note durations follow the tempo because the scheduler counts VM frames.
The monophonic `%` operator stops existing notes on its channel.
Pausing or quitting releases all sustained notes.

Mallorca intentionally differs from Orca's MIDI channel routing. Channel `0`
broadcasts to all 16 MIDI channels. Channels `1` through `15` target the
matching user-facing MIDI channel.

Run with `--debug` (`just run examples/_midi.orca --debug`) to log every MIDI
message to stderr.

## Other outputs

Mallorca sends UDP (`;`) to Pilot at `localhost:49161`. The VM produces OSC
events (`=`), but the host does not send them yet.

## Development

```sh
just fmt         # format Odin sources
just check       # type-check the host, core, and mesh
just test        # run tests for all three packages
just build       # create a debug binary at bin/mallorca
just release     # create an optimized binary
just clean       # remove build artifacts
```

## Contributing

Bug reports, fixes, documentation improvements, and focused new features are
welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for setup, testing, and pull
request guidance.

## Project structure

```text
assets/          bundled fonts (regular + italic for the hover readout)
examples/        example .orca grids
src/core/        grid, marks, events, and simulation engine
src/main.odin    window, editor, clock, rendering, and file I/O
src/midi.odin    CoreMIDI output and channel routing
src/net.odin     native host for the Phoenix relay
src/p2p/         serverless rooms and shared canvas
src/udp.odin     Pilot output
server/          Phoenix server for network mode (rooms, admin, LiveView)
CHANGELOG.md      notable user-facing changes
CONTRIBUTING.md   bug-report and pull-request guidance
Justfile         setup, build, test, and run commands
PLAN.md          architecture and roadmap
```

## Acknowledgements

Mallorca is based on the design and behavior of
[Hundred Rabbits' Orca](https://github.com/hundredrabbits/Orca) and especially
its [C port](https://github.com/hundredrabbits/Orca-c). Rendering and platform
integration are provided by [karl2d](https://github.com/karl-zylinski/karl2d).
