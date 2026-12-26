# Mallorca architecture and roadmap

[Orca-c](https://github.com/hundredrabbits/Orca-c) defines the VM semantics.
Its separation of simulation from I/O lets us test the same VM that runs
in the editor without opening a window or connecting a MIDI device.

## Reference architecture (orca-c)

```diagram
╭──────────────╮     ╭───────────────────────────╮
│  tui_main.c  │     │  sim.c                    │
│  (ncurses UI,│────▶│  orca_run(gbuffer, mbuffer│
│  clock, MIDI)│     │   h, w, tick, events, seed)│
╰──────────────╯     ╰────────────┬──────────────╯
                                  │ no IO, no MIDI, no clock
                     ╭────────────┴──────────────╮
                     │ field.c  grid of Glyphs   │
                     │ mbuffer  per-cell Marks    │
                     │ oevent_list  MIDI/OSC evts │
                     ╰───────────────────────────╯
```

Key facts that shape the port:

- The **grid** ("field") is a flat `[]u8` buffer of glyphs with width/height.
  `.` is empty. Files on disk (`.orca`) are rectangular text grids; the file
  determines the dimensions, and non-rectangular files are rejected.
- Each tick, `orca_run` scans the grid top-left to bottom-right, evaluating
  operators. Uppercase letters run every frame, lowercase on `*bang*`.
- A parallel **mark buffer** holds per-cell flags (locked, sleep,
  haste-input, input, output). It is *per-tick scratch output*: cleared at
  the start of every tick, written during the scan (lock/sleep suppress later
  evaluation within that same tick), and read by the UI for highlighting.
  Marks are never persistent simulation input.
- Operators that produce sound emit **events** (MIDI note, MIDI CC, MIDI
  pitch bend, OSC int list, UDP string) into an event list. The host decides
  what to do with them — which is exactly why we can defer MIDI: we collect
  events and drop them until M5.

## Mallorca architecture

```
src/
├── core/          # headless VM
│   ├── field.odin     # parse and serialize rectangular ASCII grids
│   ├── marks.odin     # per-cell scratch flags
│   ├── sim.odin       # operator evaluation
│   └── events.odin    # output payloads
├── p2p/           # native mesh and jam composition
├── net.odin       # Phoenix relay client
└── main.odin      # window, input, clock, rendering and file I/O
```

### State across ticks

The grid persists. Each call to [`run_tick`](src/core/sim.odin) replaces
the marks and ordered event list. A paused preview runs on a copy and
keeps only the marks.

The host reads the initial dimensions from the file. The renderer places
one glyph per cell and overlays ruler marks every eight cells. Zoom and
ruler marks leave the simulation grid unchanged.

## Feature status

See the [README](README.md#features) for shipped controls and output.
The [mesh protocol](docs/p2p-protocol.md) covers serverless rooms, including
the shared canvas. M6 and M8 below describe the separate browser relay.

### Outstanding work

- Modal editing (M7) and shared cursors (M8).
- Durable relay snapshots and crash recovery (M6 follow-up).
- A native granular engine, after the SuperCollider prototype settles its parameters.
- Desktop platforms beyond macOS. WebAssembly remains an option to explore.

## Milestones

### M1 — Window and grid display

Open a rectangular `.orca` file or start with an empty grid. Draw the
glyphs in a bundled monospace font and show dimensions in the status bar.

### M2 — Cursor and editing

Move, write, clear and save individual cells. M4 extends editing to blocks.

### M3 — Simulation

Port the Orca-c operators, including lowercase activation on a neighboring
bang. Produce all five event types before adding host delivery.

Advance four frames per beat. Support play, pause and single-step.

Check the grid, marks and ordered events after each tick. Cover scan order,
lock and sleep interactions, boundaries, deterministic randomness, lowercase
activation and all five event variants. See the [fixtures](src/core/sim_test.odin).

### M4 — Live editing

Add rectangular selections, grid resizing, insert mode and tempo controls.
Mirror copied blocks to the macOS pasteboard for use in other editors.
Undo restores both grid and cursor.

### M5 — MIDI output

Consume events in order and track sustained notes in VM frames.
The [MIDI guide](README.md#midi-output) describes routing and note releases.
Sending MIDI clock at 24 PPQN would be a separate feature.

### M6 — Browser relay

Run every grid on the native host. One clock keeps the players in time
without synchronizing machines. A late edit takes effect on a later tick.

Reusing the Odin VM avoids maintaining a second implementation in Elixir.
If per-player CPU cost becomes a bottleneck, a C ABI could expose the VM
to the server. That would also require coordinating playback across machines.

```diagram
                                          browser player B ─┐
   ╭───────────────────────────╮   ╭──────────────────────┴─╮
   │ HOST — native mallorca     │   │ Phoenix server         │◀─ browser player C
   │ • VM per player (its own + │◀─▶│ • LiveView Orca editor │
   │   one per remote player)   │   │ • presence / relay     │
   │ • clock master             │   │ • admin dashboard      │
   │ • CoreMIDI → sound         │   │   (no Orca VM)          │
   ╰───────────────────────────╯   ╰────────────────────────╯
       edits ▲          ▼ evaluated grid
```

Apply browser edits between ticks. The VM mutates cells during a scan,
so each grid needs a single writer. The native input modes in M7 can change
independently of this edit path.

The [relay protocol](docs/m6-network-protocol.md) defines the wire format,
the browser edit loop and proposals for recovery. The [server guide](server/README.md)
covers the independently built Phoenix app (`mallorca_server`).

### M7 — Modal (vim-style) editing

Most Vim command keys are also Orca operators. Use explicit modes to
distinguish commands from glyph entry. `Esc` returns to Normal mode.

Keep motions that work on a fixed rectangle of cells. Redefine or omit
commands that assume words or variable-length lines.

Keep playback, audition, arrow keys and `Cmd/Ctrl` shortcuts available
in every mode.

| Mode | Purpose | Enter | Leave |
| --- | --- | --- | --- |
| Insert | Type a glyph, then advance the cursor east (text-like) | `i` `a` `I` `A` (from Normal); launch default | `Esc` → Normal |
| Normal | Navigate the whole grid; keys are motions/commands | `Esc` (from Insert/Visual) | `i` `a` `v` … |
| Visual | Rectangular block select (reuses the M4 selection) | `v` (from Normal) | `Esc`, or an operator (`y` `d` `c`) |

Show `-- INSERT --`, `-- NORMAL --` or `-- VISUAL --` in the status bar.

**Motions in Normal and Visual modes**

- `h j k l` — left/down/up/right (arrows still work everywhere)
- `0` / `$` — first / last column of the row
- `^` — first non-empty cell in the row
- `w` / `b` — next / previous non-empty cell in the row (grid-redefined "word")
- `gg` / `G` — top / bottom row, same column
- Prefix a motion with a count to repeat it. For example, `5j` moves down five rows.

**Normal-mode edits**
- `x` — clear the cell under the cursor
- `r{glyph}` — replace one cell with the next glyph typed, stay in Normal
- `d{motion}` / `c{motion}` — clear a span (and, for `c`, enter Insert);
  `dd` / `cc` act on the whole row (clear to `.`, since rows can't be removed)
- `y{motion}` / `yy` — yank a span / the row to the clipboard
- `p` / `P` — paste the clipboard at / before the cursor (reuses the system
  pasteboard path from M4)
- `u` — undo (shares the M4 stack); `Ctrl+R` / `Cmd+Shift+Z` — redo (adds a
  redo stack)
- `.` — repeat last edit (stretch goal; may defer)

**Visual mode**

Anchor a rectangle with `v` and extend it with motions. Use `y` to copy,
`d` or `x` to clear, `c` to clear and enter Insert, or `p` to paste over it.
Press `Esc` to cancel.

**Scope**

Omit line insertion, joins and row removal on a fixed grid. Leave `:` and
`/` available for glyph entry. Ex commands, search, multiple registers and
macros are out of scope.

**Implementation**

- Replace `insert_mode` in `App` with an `Edit_Mode` enum. Track counts,
  pending operators and incomplete `g` and `r` commands alongside it.
- Handle global shortcuts before dispatching input by mode in `handle_input`.
- Resolve each motion to a target cell. Apply operators to the inclusive
  rectangle using the existing selection and clipboard helpers.
- Clear the redo stack whenever `push_undo` records a new edit.
- Keep mode handling in `main.odin` so the VM remains independent of input.

### M8 — Player awareness & shared cursors

The host and browsers can already watch other grids. Each participant
edits only their own grid.

**Proposed shared cursors.** Broadcast positions through Phoenix Presence.
Draw a labeled cursor in each player's color on both clients. Add selection
rectangles later.

**Presence-rich UI.** Playing vs. spectating, per-player activity/status,
join/leave notifications.

**Deliberately deferred.**
- Real-time collaborative editing of a *single shared* grid (still N private
  grids).
- Voice/chat and spectator replay.

**Deliverable:** two remote players plus the host each edit their own grid and
see the others' grids and cursors live in the LiveView, all sounding through the
host.

### M9 — Connection status indicator (native client)

The native window displays the active transport's status in the top-right
corner. Green means connected and red means offline. Amber means the relay
is connecting or the mesh room has no peers. Solo sessions omit the square.

### M10 — Operator hints

Both clients show operator names in italics at the lower right.
The native renderer uses a bundled italic face. The browser's `OpReadout`
hook updates the hint locally without sending a message to the host.

The operator names follow the VM procedures in `src/core/sim.odin`.

| Glyph | Name | Glyph | Name |
| --- | --- | --- | --- |
| `A` | add | `O` | offset (read) |
| `B` | subtract | `P` | push |
| `C` | clock | `Q` | query |
| `D` | delay | `R` | random |
| `E`/`N`/`S`/`W` | move (east/north/south/west) | `T` | track |
| `F` | if | `U` | euclid |
| `G` | generator | `V` | variable |
| `H` | halt | `X` | teleport |
| `I` | increment | `Y` | yump |
| `J` | jump | `Z` | lerp |
| `K` | konkat | `*` | bang |
| `L` | lesser | `#` | comment |
| `M` | multiply | `:` / `%` | midi (note / mono) |
| `!` | midi cc | `?` | pitch bend |
| `;` | udp | `=` | osc |

A lowercase operator adds `(bang)` to its name. For example, `C` reads
`clock` and `c` reads `clock (bang)`. See the [grid guide](README.md#reading-the-grid)
for argument hints and cursor fallback.
