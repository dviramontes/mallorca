# M6 network protocol

The Phoenix relay connects one native host to browser players. For a
session with several native clients, see the [mesh protocol](p2p-protocol.md).

## 1. Roles

- **Host (H)** runs one VM per grid on a single clock and emits MIDI.
- **Server (S)** maintains the roster, relays edits and caches snapshots
  in memory. It serves the LiveView editor and admin dashboard.
- **Browser (B)** edits its assigned grid and can watch any session.

Sections 2–7 describe the running demo. Sections 8–12 cover proposed changes,
current access controls and open questions.

```
        edits                       edits
  B ───────────────▶ S ───────────────────▶ H   (browser → server → host)
  B ◀─────────────── S ◀─────────────────── H   (host → server → browser)
        snapshots                   snapshots
   LiveView / Channels          TCP / NDJSON (§3)
```

## 2. Parties, links, identifiers

| Link | Parties | Transport | Framing |
| --- | --- | --- | --- |
| Host | H ↔ S | TCP | Newline-delimited JSON |
| Editor | B ↔ S | Phoenix LiveView | LiveView events |

**Identifiers**

- `room` defaults to `MYROOM`. A host can request a different room in
  `hello`. Browser routes always open the demo room.
- `pid` — player id, server-assigned, unique within a room, stable for a
  session. `pid: "host"` is reserved for the host's own grid.
- `v` identifies the protocol version. The server sends `1` in `welcome`.

**Coordinates & grid encoding**
- `x` = column (0-based, left→right); `y` = row (0-based, top→bottom).
- `grid` = a single string of length `w*h`, row-major, `.` for empty. No
  separators; dimensions come from `w`,`h`.

## 3. Transport (host ↔ server)

The host opens a TCP connection on port `4001`. Each message ends with
a newline. Escape newlines inside JSON strings, including pasted rows.

The host waits for `welcome` before switching to nonblocking reads.
TCP lets the native client use Odin's `core:net` directly. Only the browser
needs a LiveView connection.

## 4. Message envelope

The `t` field selects the message type. Receivers ignore extra fields.
The server logs unhandled types and malformed JSON.

```json
{ "t": "edit", "pid": "a1b2c3", "x": 3, "y": 1, "g": "D" }
```

## 5. Message catalog

### 5.1 Host ↔ server control

| `t` | Dir | Fields | Meaning |
| --- | --- | --- | --- |
| `hello` | H→S | `v`, `role:"host"`, `room?`, `name` | Attach to a room. |
| `welcome` | S→H | `v`, `room`, `bpm`, `playing`, `players:[{pid,name}]` | List the browsers already present. |
| `ping` | H→S | `ts` | Check the link with `--net-spike`. |
| `pong` | S→H | `ts` | Echo the timestamp. |

### 5.2 Player lifecycle (server → host)

| `t` | Fields | Meaning |
| --- | --- | --- |
| `player_join` | `pid`, `name` | Allocate a blank grid for the new player. |
| `player_leave` | `pid` | Release that player's simulation. |

### 5.3 Editing (server → host)

The host applies pending edits between ticks. Cursor movement stays in the browser.

| `t` | Fields | Meaning |
| --- | --- | --- |
| `edit` | `pid`, `x`, `y`, `g` | Write glyph `g` (a 1-char string; `.` clears) at `(x,y)` in `pid`'s grid. |
| `paste` | `pid`, `x`, `y`, `cells` | Write newline-separated rows at `(x,y)`. Clip at the grid edges. |

### 5.4 Simulation output (host → server)

| `t` | Fields | Meaning |
| --- | --- | --- |
| `snapshot` | `pid`, `w`, `h`, `grid`, `tick` | Full grid for one participant. |

The host sends browser grids after each simulation tick. It also echoes
edits and pastes immediately, even while paused.

## 6. Browser ↔ server (LiveView)

On join, the server assigns a player ID and an operator name. It monitors
the LiveView process and removes the player when that process exits.

`RoomServer` caches the latest snapshot per ID. It broadcasts updates to
the room over PubSub so spectators can follow the selected grid.

## 7. Flows

**Startup**

1. The host sends `hello` and initializes a grid for each player in `welcome`.
2. For later arrivals, the server sends `player_join`.
3. The host returns an initial snapshot for each new grid.

**Editing**

1. The browser submits an edit. The server forwards it with the player's ID.
2. The host updates the cell and returns the grid.
3. The browser renders the snapshot for the selected session.

## 8. Proposed persistence (SQLite via Ecto)

Debounce edits by about one second. Checkpoint every five seconds and
save on departure or graceful shutdown (`bye`).

| Table | Columns (sketch) | Notes |
| --- | --- | --- |
| `rooms` | `code` (pk), `host_name`, `bpm`, `playing`, `inserted_at`, `updated_at` | One per room. |
| `players` | `pid` (pk), `room_code` (fk), `name`, `token_hash`, `last_seen` | `token_hash` gates rejoin. |
| `grid_snapshots` | `pid` (fk), `w`, `h`, `grid`, `marks?`, `tick`, `updated_at` | Latest per player (upsert). |

An append-only `snapshot_history` could support dashboard replay.

## 9. Proposed recovery and errors

- **Host restart.** A validated `hello` with `resume:true` could return
  saved grids and ticks in `welcome.snapshots`.
- **Server restart.** Restore rooms and latest snapshots from SQLite.
- **Browser rejoin.** Verify an opaque player token before restoring the
  previous ID and grid.
- **Connection errors.** Reserve `error` with `code` and `msg` for
  `host_taken`, `version_mismatch` and `bad_auth`. Consider a 1 MiB line
  limit and periodic heartbeats to detect stale links.

## 10. Access controls

Use a trusted network. The dashboard uses HTTP Basic authentication.
The TCP handshake currently accepts hosts without checking a shared secret.

A proposed `auth` field would protect host attachment and takeover.
The room code identifies a session and provides no authentication.

## 11. Proposed extensions

- `resize` would carry `pid`, `w` and `h` and preserve overlapping cells.
- `transport` would request a tempo or play change. The host would echo
  `playing`, `bpm` and `tick` after applying it.
- `cursor` would share player positions across views.
- An optional `marks` field could encode each cell's flags as two hex
  digits in row-major order (`00` for no flags).

## 12. Open questions

1. At what bandwidth would grid deltas justify the extra state?
2. Which mark flags does the browser need for highlighting?
3. Should hosts use a static secret or a per-session handshake?
4. How long should persisted rooms survive a host disconnect?
