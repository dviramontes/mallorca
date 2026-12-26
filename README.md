# Mallorca

<p align="center">
  <img src="assets/icon/mallorca.png" width="280" alt="Mallorca ASCII logo with a palm tree, sun, and waves">
</p>

Mallorca is an [Odin](https://odin-lang.org/) port of
[Orca](https://github.com/hundredrabbits/Orca), the livecoding sequencer by
[Hundred Rabbits](https://100r.co/).

Type characters into a grid to program a sequence. Connect a MIDI synth to hear it.

Mallorca is pre-release software. Test your setup before a performance.

## Features

- [Edit a grid](#controls) and run it one frame at a time or at a steady tempo.
- Send [MIDI](#midi-output) to a synth or [UDP](#other-outputs) to Pilot.
- Play with [native peers](#native-peers) or [browser players](#browser-players).

## Requirements

The native editor and host require macOS for Foundation and CoreMIDI.

Install Git, [just](https://github.com/casey/just), Odin `dev-2026-12`
and [Rust via rustup](https://rustup.rs/). Every native build links the
fofoca networking library, including solo builds.

If you use mise, run `mise install odin just` in the checkout.
The first build needs network access for the Rust dependencies.

## Getting started

Clone the repository and fetch the pinned versions of karl2d and fofoca.

```sh
git clone https://github.com/dviramontes/mallorca.git
cd mallorca
just setup
```

Work on a copy of the [MIDI example](examples/_midi.orca) to protect the
original from autosave.

```sh
cp -i examples/_midi.orca sketch.orca
just run sketch.orca
```

In your synth or DAW, select **mallorca out** as a MIDI input. Hold
`Enter` to test the connection with middle C. Press `Space` to start playback.

### Saving

The editor writes the current grid to the opened file every five seconds,
even during playback. Write errors appear in the status line.

Run `just run` for a blank 57×25 grid. **Autosave overwrites
`untitled.orca` in the working directory**, even if the file already exists.
To use a different path, create an empty file and open it with `just run`.

Grid files contain rectangular rows of printable ASCII. A dot marks an empty cell.

## Controls

These shortcuts apply to your own grid in the native editor.
You can substitute `Ctrl` for `Cmd`.

| Input | Action |
| --- | --- |
| Arrow keys or left click | Move the cursor |
| Letters, digits or operator symbols | Replace the character under the cursor |
| `Tab` | Toggle insert mode, which moves right after typing |
| `Shift` + arrows | Extend a rectangular selection |
| `Cmd+A` | Select the whole grid |
| `Backspace`, `Delete` or `.` | Clear the selection or current cell |
| `Cmd+C` / `Cmd+X` | Copy or cut the selection or current cell |
| `Cmd+V` | Paste at the cursor, clipping at the grid edges |
| `Cmd+Z` | Undo an edit or resize |
| `Cmd` + arrows | Left/up remove a column/row, right/down add one |
| `Cmd++` / `Cmd+-` | Zoom in or out from 50% to 300% |
| `Space` | Play or pause |
| `<` / `>` | Lower or raise the tempo by 1 BPM |
| `Cmd+F` | Release sustained notes and step your grid one frame |
| `Cmd+B` | Toggle program outlines |
| `Cmd+G` | Toggle the operator guide |
| `Cmd+S` | Save immediately |
| `Cmd+Q` | Quit |

In insert mode, `Backspace` moves left before clearing.

### Reading the grid

Thin outlines trace groups of cells that share an edge. Resting outputs
and gaps inside tracks can connect cells. Diagonal neighbors stay separate.

When a group emits MIDI, OSC or a nonempty UDP message, its gray outline
brightens slightly. The shade holds between beats and resets on edit.
In a jam, outlines follow your local program.

The simulation runs four frames per beat and starts at 120 BPM.
Uppercase operators run every frame unless blocked. Lowercase operators
need a bang (`*`) immediately above, below, left or right.

Colors mark inputs, haste inputs, outputs and locked cells. A green border
indicates playback or a held audition note. The status line shows the file,
grid size, cursor position, frame, tempo and playback state. `ins` means
insert mode is on.

Hover over an operator to see its name in either editor. The native editor
also shows argument hints in amber. If the pointer has no hint, look at
the lower right for the edit cursor's hint.

## MIDI output

Mallorca creates a virtual CoreMIDI source. It also sends to the first
CoreMIDI destination available at startup, which can be software or hardware.
The status line shows `midi` for the source alone and `midi+dev` when a
destination is present.

| Operator | Output |
| --- | --- |
| `:` | Note |
| `%` | Note that first releases sustained notes with the same channel selector |
| `!` | Control change |
| `?` | Pitch bend |

The five cells after `:` or `%` set channel, octave, note, velocity and length.
Length counts simulation frames. Pausing or quitting releases sustained notes.

Channel `0` broadcasts to all 16 channels. Selectors `1` through `9` and
`a` through `f` target MIDI channels 1 through 15.

Run `just run sketch.orca --debug` to log outgoing messages to stderr.

## Other outputs

The `;` operator sends UDP strings to Pilot at `127.0.0.1:49161`.

The `=` operator sends OSC to `127.0.0.1:57120`, where SuperCollider's
language listens by default. Use `--osc-port=N` for another port. `=a2xy` sends the
integers 33 and 34 to `/a`. The first operand is the path, the second
is the number of values. Letters carry no case, so `c` and `C` both send 12.

### Granular synthesis

This prototype plays clouds of grains in [SuperCollider](https://supercollider.github.io/).

1. Open [grain.scd](examples/grain.scd) in SuperCollider and evaluate
   the block with `Cmd+Return`.
2. Run a copy of the example with `cp -i examples/grain.orca cloud.orca`
   and `just run cloud.orca`, then press `Space`.

`=g8` takes a voice, a two-digit sample position, grain size, density,
pitch, level and length. Triggering a live voice again glides it to the
new values over the length. Pitch changes at once. The script documents
each range, and sets the sample and the tempo, which OSC does not carry.

## Quickstart: hosting and joining a room

Choose one mode per launch. In the native window, press the backtick key
to cycle through grids or hold `Shift` with it to go backwards.
Other players' grids are read-only.

### Native peers

1. Run `just create-room`. Share the hash printed in the terminal.
   You can also copy it with `Cmd+R` while viewing your own grid.
2. Each peer runs `just join-room HASH`, replacing `HASH` with that value.

Each peer runs their own grid and sends snapshots to the others.
The shared canvas overlays those snapshots. Peers share tempo and playback
changes. See the [mesh options](docs/p2p-protocol.md#7-cli-flag-grammar).

### Browser players

The Phoenix relay needs Erlang and Elixir 1.17 or later in the 1.x series.
Use a trusted network. The web interface listens on loopback.
The host listener accepts TCP connections on port 4001 across network interfaces.

The native host runs the players' grids on one clock and sends their MIDI.

1. Run `just server-setup` once to fetch dependencies and create the SQLite database.
2. Run `just server` and wait for Phoenix to start.
3. In another terminal, run `just host`. A green square means connected,
   amber means connecting and red means offline. Press `Space` to play.
4. On the server machine, open [localhost:4000](http://localhost:4000).
   Select your session in `MYROOM` to edit it or another session to watch.

For a host without a window, use `just run "" --net-host --headless` in
step 3. It runs automatically at 120 BPM.

The [admin dashboard](http://localhost:4000/admin) shows session grids.
The default username is `admin` and the password is `mallorca`.

## Development

| Command | Result |
| --- | --- |
| `just check` | Type-check the host, core and mesh |
| `just test` | Test all three packages |
| `odin test src/core` | Test the simulation alone |
| `just fmt` | Format Odin files with `odinfmt` |
| `just build` | Build a debug executable and app bundle |
| `just release` | Build an optimized `bin/mallorca` |
| `just bundle` | Build an optimized, ad-hoc signed `bin/Mallorca.app` |
| `just clean` | Remove `bin/` |

Open the [code walkthrough](docs/walkthrough.html) locally to follow an
edit from the grid to MIDI output. Use the left and right arrows to navigate
and press `n` for notes.

See [CONTRIBUTING.md](CONTRIBUTING.md) for bug reports and pull requests
and [CHANGELOG.md](CHANGELOG.md) for release history.

## NEXT

These ideas are still open in the [roadmap](PLAN.md#outstanding-work).

- Add a native granular engine and a dedicated cloud operator.
- Add modal editing and shared cursors.
- Restore browser sessions after a relay crash.
- Port the native app to other desktop platforms.

## Acknowledgements

Mallorca builds on [Hundred Rabbits' Orca](https://github.com/hundredrabbits/Orca).
[Orca-c](https://github.com/hundredrabbits/Orca-c) is the reference for
simulation behavior. [karl2d](https://github.com/karl-zylinski/karl2d)
provides the window and rendering. [fofoca](https://github.com/fofoca-network/fofoca)
connects native peers.
