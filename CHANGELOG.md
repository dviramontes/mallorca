# Changelog

All notable changes to Mallorca are documented in this file.

## [Unreleased]

### 2026-12-14

- Left-click a cell to move the cursor and clear the selection. Type to replace
  the character at that position.
- The app icon and README now feature an ASCII island drawn with JetBrains Mono.
- Added a [code walkthrough](docs/walkthrough.html) with presenter notes and
  a demo that follows a grid edit through the VM to MIDI output.
- Updated karl2d to `beta-2026-12` and pinned Odin to `dev-2026-12` for local
  builds and CI. Run `mise install odin` and `just setup` to update an existing
  checkout. karl2d now handles macOS modifier keys directly.

### Earlier changes

[2026.08.02] feat: adds serverless p2p rooms: two Mallorca instances discover and jam without a central server. The mesh runs off the render thread and stays idle until a room is opened. Alongside that are macOS polish fixes (Dock icon, menus, HUD layout) and stable per-peer colors on the jam canvas.

[2026.08.01] update: keyboard zoom for the grid display — `Cmd/Ctrl` + `+` / `-` scales cells and font between 50% and 300% withou changing the simulation grid

### Changed

- Changed MIDI channel routing from Orca's default behavior:
  - Channel `0` broadcasts each outgoing MIDI message to all 16 MIDI channels.
  - Channels `1` through `15` send only to the matching user-facing MIDI
    channel.

  This is an intentional departure from Orca compatibility.
