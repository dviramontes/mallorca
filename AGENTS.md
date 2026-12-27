# AGENTS.md

Mallorca is a native [Odin](https://odin-lang.org/) port of
[Orca](https://github.com/hundredrabbits/Orca), the livecoding sequencer.
[Orca-c](https://github.com/hundredrabbits/Orca-c) (not the JS version) is the
semantic reference for all VM behavior.

## Setup (required before first build)

Run `just setup` before any build, check, or launch. It fetches karl2d
and [fofoca](https://github.com/fofoca-network/fofoca) into ignored directories.
Both checkouts use detached HEADs to keep them at the exact `karl2d_rev`
and `fofoca_rev` commits in the `Justfile`.

Treat both directories as disposable. Never commit in either. You can rerun
setup safely. It removes only the known legacy macOS modifier patch.

### Building fofoca

Install rustup. The first build needs network access for the pinned Rust
toolchain and patched `iroh` and `iroh-gossip` dependencies.

The native recipes invoke `just fofoca` automatically. It builds the FFI
static library and copies it to `fofoca/lib/`. All native builds link it,
including solo sessions.

For a quick experiment, edit `fofoca/` locally and run `just check`.
For a lasting change, push a branch from a separate clone of the engine,
update `fofoca_rev` here, and rerun `just setup`. Change either pin deliberately.

Use `just profile` for timing instrumentation. Check the
[baseline limitation](docs/ffi-cost.md#method) before using `just measure`. The engine repository
documents the [crate split](https://github.com/fofoca-network/fofoca/blob/main/docs/mesh-slimming.md).

## Multiplayer

Choose one transport at launch. They share the `Remote_View` rendering
interface in `main.odin`.

- **[Mesh](docs/p2p-protocol.md)** (`--create-room` or `--join-room`).
  `src/p2p/` stores remote grids as snapshots. Never tick them locally.
- **[Phoenix relay](docs/m6-network-protocol.md)** (`--net-host`).
  `src/net.odin` applies browser edits and ticks one VM per player.
  See the [launch instructions](README.md#browser-players).

## Commands

```sh
just check              # type-check src, src/core and src/p2p
just test               # test all three packages
just run [file]         # debug build & run, optionally loading an .orca file
just create-room [file] # run and open a new p2p room
just join-room <hash> [file]  # run and join an existing p2p room
just build              # debug binary -> bin/mallorca, wrapped in bin/Mallorca.app
just release            # optimized binary (-o:speed) -> bin/mallorca
just bundle             # optimized, ad-hoc signed bin/Mallorca.app
just clean               # remove bin/
```

### macOS builds

`just build` and `just bundle` both replace `bin/Mallorca.app`. The last
recipe determines whether it contains a debug or optimized binary.

Keep `min_os` in sync with the bundle's minimum system version. Expect
linker warnings about Rust dependencies built for newer macOS versions.
Those builds ignore `MACOSX_DEPLOYMENT_TARGET`.

Use `just bundle` for a signed app. A linker signature alone leaves
`Info.plist=not bound` and `Sealed Resources=none`.

Edit `assets/icon/render_icon.swift` and run `just icon` to regenerate
the iconset and `assets/mallorca.icns`. The SVG is a reference.
Keep the Dock sizing and corner geometry documented in the Swift source.

### Direct Odin commands

Run a single core test by name:

```sh
odin test src/core -define:ODIN_TEST_NAMES=core.test_midi_note_numbers
```

**Every `odin` invocation for the `src` package must pass
`-define:KARL2D_AUDIO_BACKEND=nil`**. The Justfile supplies this flag.

Currently macOS-only: `src/main.odin` imports `core:sys/darwin/Foundation`.
Guard platform code with `#+build` when porting to other OSes.

## Architecture

Keep the VM independent of all I/O.

- **`src/core/` (package `core`)** — the VM. Has **no** rendering, timing,
  MIDI, or filesystem access, which keeps it testable headlessly.
  - `field.odin` — `Grid` (flat `[]u8` of glyphs, `.` is empty). `parse_field`
    / `serialize_field` operate on **byte slices**, never files; dimensions
    come from the parsed data and non-rectangular input is rejected.
  - `marks.odin` — `Mark` bit_set per cell. This buffer is **per-tick scratch
    output**: cleared at the start of every tick, written during the scan
    (lock/sleep suppress later evaluation within the same tick), read by the UI
    for highlighting. Never persistent simulation input.
  - `events.odin` defines the five Orca-c event variants. Only the host
    delivers events. See [MIDI](README.md#midi-output) and
    [other outputs](README.md#other-outputs).
  - `sim.odin` — the VM. `run_tick` scans the grid top-left to bottom-right;
    uppercase operators run every frame, lowercase only on a neighboring `*`
    bang. One big `switch` in `run_tick` dispatches each glyph to its `op_*`
    proc.

- **`src/p2p/` (package `p2p`)** owns rooms, the FFI worker and jam composition.
  Keep `App` out of this package. Return decisions from `roster_tick` as a
  `Roster_Result` for `apply_roster` in the host.
  - `fofoca_ffi.odin` is the raw C binding, mirroring
    `fofoca/crates/fofoca-ffi/include/fofoca.h`. Its entry points keep the
    header's bare names (`open`, `recv`, `send`) via `@(link_name)`, which is
    why the room opener is `p2p.start` rather than `p2p.open`.

- **`src/main.odin` (package `main`)** — the host. Owns the karl2d window,
  input, rendering, the clock, and **all** file I/O. The `App` struct holds all
  application state; `main` reads a file into a byte slice and calls
  `core.parse_field`.

### The tick contract

```odin
// Mutates grid; clears and rewrites marks and events for this tick.
run_tick :: proc(grid: Grid, marks: []Mark, tick, seed: uint, events: ^[dynamic]Event)
```

When paused, call `preview_marks` only after a load or edit (`app.dirty`).
Keep the preview marks and discard the scratch grid and events.

### Timing

Use `frame_seconds` in `main.odin` for the four frames per beat (default
120 BPM). Count note durations in VM frames. Accumulate elapsed time and
advance whole ticks up to `MAX_TICKS_PER_FRAME`. Never derive the tick
number from wall time.

### Conventions

- Do not add comments to code unless explicitly instructed.
- Glyphs are `u8`, ASCII only — same as orca-c. Many bit tricks in `sim.odin`
  (case folding, note numbers) are ported verbatim from `sim.c`.
- Unprefixed Odin imports are relative to the importing file's directory, so
  `main.odin` uses `import k2 "../karl2d"` and `import orca "core"`.
- Ruler `+` markers (every 8 cells) are a rendering overlay only — never
  written into the field.

See [PLAN.md](PLAN.md) for the Orca-c architecture and milestone roadmap.
