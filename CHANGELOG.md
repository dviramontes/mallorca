# Changelog

All notable changes to Mallorca are documented in this file.

## [Unreleased]

### 2026-12-25

- The `=` operator now sends OSC to `127.0.0.1:57120`. Change the port with
  `--osc-port`.
- Added a granular synthesis prototype for SuperCollider in
  `sketches/grain/grain.scd`, with a matching `sketches/grain/grain.orca`.
- Added `sketches/dnb/bass.scd`, a SuperCollider bass line that follows the notes in
  `sketches/dnb/bass.orca`.
- The native editor outlines connected program cells in faint gray.
  MIDI or UDP activity brightens the outline slightly. Toggle with `Cmd/Ctrl+B`.
- The operator guide (`Cmd/Ctrl+G`) now shrinks to fit any window size.

### 2026-12-14

- Left-click a cell to move the cursor and clear the selection. Type to replace
  the character at that position.
- The app icon and README now feature an ASCII island drawn with JetBrains Mono.
- Added a [code walkthrough](docs/walkthrough.html) with presenter notes and
  a demo that follows a grid edit through the VM to MIDI output.
- Pinned Odin to `dev-2026-12` for local builds and CI.
- Updated karl2d to `beta-2026-12`, which handles macOS modifier keys.

To update an existing checkout, run `mise install odin` and `just setup`.

### 2026-08-02

- Added serverless rooms for native players. The mesh worker starts when a
  room opens and runs separately from the render thread.
- Assigned stable peer colors on the jam canvas.
- Updated the macOS Dock icon, menus and HUD layout.

### 2026-08-01

- Use `Cmd/Ctrl` + `+` / `-` to zoom from 50% to 300%. The simulation
  grid keeps its dimensions.

### Changed

- Changed MIDI channel routing from Orca's default behavior:
  - Channel `0` broadcasts each outgoing MIDI message to all 16 MIDI channels.
  - Channels `1` through `15` send only to the matching user-facing MIDI
    channel.
