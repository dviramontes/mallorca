# P2P room protocol

Native peers exchange snapshots over the [fofoca](https://github.com/fofoca-network/fofoca)
mesh. Browser sessions use the separate [Phoenix relay](m6-network-protocol.md).

See `src/p2p/` for the room state machine and `fofoca_ffi.odin` for the C binding.

## 1. Model

Each peer runs its own grid and broadcasts the evaluated result. Other
peers display the latest snapshot without ticking it. No peer hosts the room.

Replaying edits would let replicas diverge. Operators mutate cells and
random results depend on the tick number.

## 2. Transport

A message is one JSON object followed by `\n`. A mesh frame may carry
part of a line or several lines.

The worker receives frames. The render thread ignores self-echoes, buffers
bytes by sender nickname and applies complete lines in order.

## 3. Message catalog

The receiver accepts `t: "snapshot"` and ignores unknown fields and types.
The frame identifies the sender.

| Field | Meaning |
| --- | --- |
| `w`, `h` | Grid width and height |
| `grid` | Row-major string of `w*h` glyphs with `.` for empty cells |
| `tick` | Sender's simulation tick |
| `ink` (optional) | Sparse list of `{x,y,s}` entries for user edits. Each `s` is a positive sequence number local to the sender. |

### Jam canvas (last-write-wins)

The renderer chooses a glyph and color for each cell.

1. Among local and every remote, the entry with the highest ink `s` wins —
   including when that glyph is `.` (a clear beats an older remote glyph).
2. Winner color: local → white (author's own ink); remote → that peer's
   palette color, chosen by hashing their nickname into `REMOTE_TINTS`.
3. If every `s` is 0 (no user claim on that cell): legacy behavior — local
   glyph if non-empty, else remotes in join order on empty local cells.

Composition affects only the display. Each player's MIDI follows their own grid.

### Snapshot frequency

With peers present, broadcast at most once per tick during playback
(eight times per second at 120 BPM) and after edits while paused.
An example grid costs about 1.5 KB per snapshot before additional ink.

## 4. Presence

Once per second the worker publishes a roster. `roster_tick` compares
nicknames with the previous roster once per new generation.

- **Join.** Allocate a display grid and assign a view ID in join order.
  Send the newcomer a directed snapshot because the mesh retains no history.
- **Leave.** Free the grid and partial receive buffer.
- **Unreadable roster with a positive peer count.** Keep existing peers.
  The roster may have grown during the read.
- **Own nickname in roster.** Warn once about a collision. The mesh routes
  by peer identity, but the application groups incoming bytes by nickname.

The status line announces joins and departures.

A peer joining in `--join-room` mode with zero peers for 15 consecutive
seconds gets a one-shot hint that the room id may be wrong.

## 5. Presence status (connection indicator)

Local UI state only, never sent on the wire, driven by `mesh_peer_count()`:

| Status | Meaning |
| --- | --- |
| `Offline` | No room open, or the mesh reported an error. |
| `Alone` | Room open, 0 peers. |
| `Connected` | Room open, ≥1 peer. |

## 6. Shared transport state (bpm/playing)

Peers share `bpm` and `playing` through fofoca's replicated JSON document.
The last merge for each key wins.

- **Local change.** `share_transport` sends an RFC 7386 merge immediately.
- **Roster update.** Adopt a field only if it differs from both the local
  value and the last value sent or adopted. A remote pause releases
  sustained notes.

Tracking `last_synced_*` on both paths prevents a peer from announcing
its own update as a remote change.

## 7. CLI flag grammar

```
mallorca [file] [--create-room | --join-room=<HASH>] [--room-name=<NAME>]
         [--nick=<NICK>] [--private] [--no-mdns] [--no-dht] [--no-relay]
         [--max-peers=<N>]
```

- `--create-room` / `--join-room=<HASH>` are mutually exclusive; every other
  room flag requires one of them to be present.
- The room opens before the window. Success prints the hash and join hint
  to stdout. Failure prints the mesh error to stderr and exits.
- Pass the bare base58 hash to `--join-room`.
- Default `--nick` is `$USER-<4 lowercase hex>`.
- Rooms are public by default. Use `--private` to disable public discovery.
- Disable individual services with `--no-mdns`, `--no-dht` or `--no-relay`.
- `--max-peers=N` limits HyParView neighbors and PeerInfo dials.
  Omitting the flag or passing zero selects the default of 64.
- Use relay flags such as `--net-host` in a separate session.

## 8. Edge cases

- **Mistyped hash.** An empty room and an unknown room look identical
  to the mesh. See the join hint in section 4.
- **Dropped frames.** A lost fragment can invalidate a JSON line. The next
  complete snapshot restores the grid.
- **Slow sender.** Partial lines survive until the sender leaves the roster.
- **Grid resize mid-session:** every snapshot carries `w`/`h`; a receiver
  reallocates the peer's sim grid on a dimension change.
