// Serverless rooms and snapshot exchange. See docs/p2p-protocol.md.
package p2p

import orca "../core"
import "core:c"
import "core:encoding/json"
import "core:fmt"
import "core:strings"

Status :: enum {
	Offline,
	Alone,
	Connected,
}

// Display replica of a peer’s grid. Never advance it locally.
Peer_Sim :: struct {
	grid:      orca.Grid,
	marks:     []orca.Mark,
	seqs:      []u64, // per-cell user-edit generation; 0 = never user-touched
	tick:      uint,
	name:      string,
	tint:      int, // REMOTE_TINTS index from hash(name); for draw color only
	view_id:   int, // unique join-order id for ` view cycling (not color)
	announced: bool, // greeted once (backfill + join notice); apply & roster share it
}

// One sparse ink entry on the wire: cell coords + that peer's edit seq.
Ink_Cell :: struct {
	x: int,
	y: int,
	s: u64,
}

// Tint sentinel from jam_pick: negative means the local peer won the cell.
JAM_LOCAL :: -1

// One remote candidate for a jam cell.
Jam_Remote_Cell :: struct {
	glyph: u8,
	seq:   u64,
	tint:  int,
}

// Room options for start.
Cli_Opts :: struct {
	join_hash: string, // "" => create a new room
	room_name: string,
	nick:      string,
	private:   bool,
	no_mdns:   bool,
	no_dht:    bool,
	no_relay:  bool,
	max_peers: int,
}

State :: struct {
	pipe:                ^Pipe,
	// Only open rooms allocate a worker and queues.
	worker:              ^Worker,
	room_name:           string,
	hash:                string,
	nick:                string,
	sims:                map[string]^Peer_Sim,
	next_view_id:        int, // monotonic; assigned to each new Peer_Sim.view_id
	rx:                  map[string]^[dynamic]u8, // per-nick partial-line buffer
	rx_batch:            [dynamic]Inbound, // reused drain buffer for poll
	roster_gen:          u64, // last Roster_Snapshot generation reconciled
	peer_count:          int,
	status:              Status,
	join_mode:           bool, // opened via --join-room (drives the alone hint)
	warned_collision:    bool, // own nickname seen in the roster (warn once)
	alone_elapsed:       f32, // join-mode seconds spent with 0 peers
	alone_hint_shown:    bool,
	last_synced_bpm:     int, // last bpm value reconciled with the shared doc (ours or adopted)
	last_synced_playing: bool,
}

// Playback settings shared through the room document.
Transport_Msg :: struct {
	bpm:     int,
	playing: bool,
}

// Field names match the snapshot JSON keys.
Snapshot_Msg :: struct {
	t:    string,
	w:    int,
	h:    int,
	grid: string,
	tick: uint,
	ink:  []Ink_Cell, // sparse user-edit seqs (seq > 0); omitted by old peers
}

// Create a room when join_hash is empty, otherwise join it. Print the hash
// and join hint on success.
//
// Call before opening the window. Endpoint creation and discovery block the
// caller.
start :: proc(cli: Cli_Opts) -> (st: State, ok: bool) {
	st.sims = make(map[string]^Peer_Sim)
	st.rx = make(map[string]^[dynamic]u8)
	st.status = .Alone
	st.join_mode = cli.join_hash != ""

	fofoca_cstr: cstring = nil
	if cli.join_hash != "" {
		fofoca_cstr = strings.clone_to_cstring(cli.join_hash, context.temp_allocator)
	}
	name_cstr: cstring = nil
	if cli.room_name != "" {
		name_cstr = strings.clone_to_cstring(cli.room_name, context.temp_allocator)
	}
	nick_cstr := strings.clone_to_cstring(cli.nick, context.temp_allocator)

	opts := Opts {
		mesh      = fofoca_cstr,
		topic     = nil,
		nick      = nick_cstr,
		name      = name_cstr,
		is_public = 0 if cli.private else 1,
		mdns      = 0 if cli.no_mdns else 1,
		dht       = 0 if cli.no_dht else 1,
		relay     = 0 if cli.no_relay else 1,
		max_peers = c.size_t(cli.max_peers),
	}

	pipe := open(&opts)
	if pipe == nil {
		delete(st.sims)
		delete(st.rx)
		return {}, false
	}
	st.pipe = pipe
	// Borrowed accessors on the Rust handle — plain field reads, no event-loop
	// round trip. Cloned here while we still own the pipe exclusively; after
	// worker_start only the worker may touch it.
	st.hash = clone_cstring(id(pipe))
	st.room_name = clone_cstring(name(pipe))
	st.nick = clone_cstring(nickname(pipe))
	st.rx_batch = make([dynamic]Inbound, 0, 32)
	st.worker = worker_start(pipe)

	fmt.printfln("mallorca: room %q open  (%s)", st.room_name, st.nick)
	fmt.println(st.hash)
	fmt.printfln("mallorca: join with: mallorca --join-room=%s", st.hash)
	if cli.max_peers == 0 {
		fmt.printfln("mallorca: max peers: %d (default)", DEFAULT_MAX_PEERS)
	} else {
		fmt.printfln("mallorca: max peers: %d", cli.max_peers)
	}

	return st, true
}

// Drain the worker inbox on the render thread and ignore self-echoes.
poll :: proc(st: ^State) {
	if st.worker == nil {
		return
	}
	worker_drain_inbox(st.worker, &st.rx_batch)
	for f in st.rx_batch {
		defer inbound_destroy(f)
		if f.nick == st.nick || f.eof {
			continue
		}
		feed(st, f.nick, f.bytes)
	}
	clear(&st.rx_batch)
}

// Apply complete lines and keep the trailing fragment for this sender.
feed :: proc(st: ^State, nick: string, bytes: []u8) {
	rxbuf, has := st.rx[nick]
	if !has {
		rxbuf = new([dynamic]u8)
		st.rx[strings.clone(nick)] = rxbuf
	}
	append(rxbuf, ..bytes)
	for {
		idx := index_byte(rxbuf[:], '\n')
		if idx < 0 {
			break
		}
		apply(st, nick, string(rxbuf[:idx]))
		remaining := len(rxbuf) - (idx + 1)
		copy(rxbuf[:remaining], rxbuf[idx + 1:])
		resize(rxbuf, remaining)
	}
}

// Replace the sender’s display grid, ink and marks from a snapshot. Ignore
// other message types.
@(private = "file")
apply :: proc(st: ^State, nick: string, line: string) {
	msg: Snapshot_Msg
	if json.unmarshal(transmute([]u8)line, &msg, allocator = context.temp_allocator) != nil {
		return
	}
	if msg.t != "snapshot" || msg.w <= 0 || msg.h <= 0 {
		return
	}

	sim, found := st.sims[nick]
	if !found {
		sim = new_sim(st, nick, msg.w, msg.h)
		st.sims[strings.clone(nick)] = sim
	} else if sim.grid.width != msg.w || sim.grid.height != msg.h {
		orca.destroy_grid(&sim.grid)
		sim.grid = orca.make_grid(msg.w, msg.h)
		delete(sim.marks)
		sim.marks = orca.make_marks(sim.grid)
		delete(sim.seqs)
		sim.seqs = make([]u64, msg.w * msg.h)
	}

	n := min(len(sim.grid.cells), len(msg.grid))
	copy(sim.grid.cells[:n], transmute([]u8)msg.grid[:n])
	sim.tick = msg.tick
	apply_ink(sim, msg.ink)
	orca.preview_marks(sim.grid, sim.marks, sim.tick, 0)
}

// Reset peer seqs from a full sparse ink list (every seq > 0 on the sender).
// Cells absent from ink become 0.
apply_ink :: proc(sim: ^Peer_Sim, ink: []Ink_Cell) {
	for &s in sim.seqs {
		s = 0
	}
	w := sim.grid.width
	h := sim.grid.height
	for cell in ink {
		if cell.x < 0 || cell.y < 0 || cell.x >= w || cell.y >= h {
			continue
		}
		sim.seqs[cell.y * w + cell.x] = cell.s
	}
}

// Sparse list of every cell with seq > 0 (full set each snapshot / backfill).
ink_from_seqs :: proc(
	seqs: []u64,
	width: int,
	height: int,
	allocator := context.temp_allocator,
) -> []Ink_Cell {
	if width <= 0 || height <= 0 || len(seqs) < width * height {
		return nil
	}
	ink := make([dynamic]Ink_Cell, 0, 16, allocator)
	for y in 0 ..< height {
		for x in 0 ..< width {
			s := seqs[y * width + x]
			if s > 0 {
				append(&ink, Ink_Cell{x = x, y = y, s = s})
			}
		}
	}
	return ink[:]
}

// The highest edit sequence wins, including clears. With no edits, prefer a
// nonempty local glyph and then the first nonempty remote.
//
// Supply remotes in stable order to keep that fallback deterministic.
jam_pick :: proc(
	local_glyph: u8,
	local_seq: u64,
	remotes: []Jam_Remote_Cell,
) -> (
	glyph: u8,
	tint: int,
) {
	best_seq: u64 = 0
	best_glyph := local_glyph
	best_tint := JAM_LOCAL
	any_claim := local_seq > 0
	if local_seq > 0 {
		best_seq = local_seq
	}
	for r in remotes {
		if r.seq > 0 {
			any_claim = true
			if r.seq > best_seq {
				best_seq = r.seq
				best_glyph = r.glyph
				best_tint = r.tint
			}
		}
	}
	if any_claim {
		return best_glyph, best_tint
	}
	// No user claims: legacy jam overlay — local glyph, else remotes in order.
	if local_glyph != orca.EMPTY_GLYPH {
		return local_glyph, JAM_LOCAL
	}
	for r in remotes {
		if r.glyph != orca.EMPTY_GLYPH {
			return r.glyph, r.tint
		}
	}
	return orca.EMPTY_GLYPH, JAM_LOCAL
}

// Broadcast our own grid. Skipped when nobody is in the room.
send_own :: proc(st: ^State, grid: orca.Grid, tick: uint, seqs: []u64) {
	if st.peer_count == 0 {
		return
	}
	send_snapshot(st, "", grid, tick, seqs)
}

// Send a new peer the current grid. The mesh retains no history.
send_own_to :: proc(st: ^State, to: string, grid: orca.Grid, tick: uint, seqs: []u64) {
	send_snapshot(st, to, grid, tick, seqs)
}

// Return a heap-owned, newline-terminated snapshot or nil on encoding
// failure. The worker may read it after the current frame ends.
@(private = "file")
build_snapshot :: proc(grid: orca.Grid, tick: uint, seqs: []u64) -> []u8 {
	snap := Snapshot_Msg {
		t    = "snapshot",
		w    = grid.width,
		h    = grid.height,
		grid = string(grid.cells),
		tick = tick,
		ink  = ink_from_seqs(seqs, grid.width, grid.height),
	}
	// json.marshal, never fmt: fmt treats '{' as a directive and mangles JSON.
	data, err := json.marshal(snap, allocator = context.temp_allocator)
	if err != nil {
		return nil
	}
	line := make([]u8, len(data) + 1)
	copy(line, data)
	line[len(data)] = '\n'
	return line
}

// An empty recipient broadcasts to the room.
@(private = "file")
send_snapshot :: proc(st: ^State, to: string, grid: orca.Grid, tick: uint, seqs: []u64) {
	if st.worker == nil {
		return
	}
	line := build_snapshot(grid, tick, seqs)
	if line == nil {
		return
	}
	worker_enqueue(st.worker, Send_Req{to = strings.clone(to), payload = line})
}

// Publish local playback settings if a room is open. Remember the values to
// suppress echoes during reconciliation.
share_transport :: proc(st: ^State, bpm: int, playing: bool) {
	if st.worker == nil {
		return
	}
	st.last_synced_bpm = bpm
	st.last_synced_playing = playing
	merge := build_transport_merge(bpm, playing)
	if merge == "" {
		return
	}
	worker_enqueue(st.worker, Merge_Req{json = merge})
}

// Return a heap-owned RFC 7386 merge document or "" on encoding failure.
@(private = "file")
build_transport_merge :: proc(bpm: int, playing: bool) -> string {
	msg := Transport_Msg {
		bpm     = bpm,
		playing = playing,
	}
	// json.marshal, never fmt: fmt treats '{' as a directive and mangles JSON.
	data, err := json.marshal(msg, allocator = context.temp_allocator)
	if err != nil {
		return ""
	}
	return strings.clone(string(data))
}

// Only the nickname field of each roster entry is needed.
@(private = "file")
Fofoca_Roster_Entry :: struct {
	nickname: string,
}

@(private = "file")
Fofoca_Roster :: struct {
	peers: []Fofoca_Roster_Entry,
}

// Return ok=false for empty or malformed input. An unreadable roster cannot
// establish that everyone left.
parse_roster_nicks :: proc(
	peers_json: string,
	allocator := context.temp_allocator,
) -> (
	nicks: []string,
	ok: bool,
) {
	if peers_json == "" {
		return nil, false
	}
	roster: Fofoca_Roster
	if json.unmarshal(transmute([]u8)peers_json, &roster, allocator = allocator) != nil {
		return nil, false
	}
	nicks = make([]string, len(roster.peers), allocator)
	for entry, i in roster.peers {
		nicks[i] = entry.nickname
	}
	return nicks, true
}

// Host actions requested by roster reconciliation. Status messages use the
// caller’s allocator and appear in arrival order.
Roster_Result :: struct {
	statuses:    []string,
	bpm:         Maybe(int), // adopt this bpm from the shared doc
	playing:     Maybe(bool), // adopt this play state from the shared doc
	flush_notes: bool, // remote paused us: silence sustained notes
}

// Reconcile each worker generation once. The alone timer assumes one fresh
// roster per second.
roster_tick :: proc(
	st: ^State,
	grid: orca.Grid,
	tick: uint,
	edit_seqs: []u64,
	bpm: int,
	playing: bool,
	bpm_min: int,
	bpm_max: int,
	allocator := context.temp_allocator,
) -> (
	res: Roster_Result,
) {
	// Assign statuses before each return. Odin copies named results before
	// deferred assignments run.
	out := make([dynamic]string, allocator)

	if st.worker == nil {
		res.statuses = out[:]
		return
	}

	// Consume any error the worker captured.
	if msg := worker_take_error(st.worker); msg != "" {
		defer delete(msg)
		append(&out, fmt.aprintf("mesh: %s", msg, allocator = allocator))
	}

	snap, fresh := worker_take_roster(st.worker, st.roster_gen)
	if !fresh {
		res.statuses = out[:]
		return
	}
	defer delete(snap.peers_json)
	defer delete(snap.state_json)
	st.roster_gen = snap.generation

	st.peer_count = snap.peer_count
	st.status = .Connected if st.peer_count > 0 else .Alone

	peers, roster_ok := parse_roster_nicks(snap.peers_json, context.temp_allocator)
	// Keep existing peers when a positive count contradicts an unreadable
	// roster.
	roster_usable := roster_ok && !(len(peers) == 0 && st.peer_count > 0)
	if roster_usable {
		seen := make(map[string]bool, allocator = context.temp_allocator)
		collision := false
		for nick in peers {
			if nick == st.nick {
				collision = true
				continue
			}
			seen[nick] = true
			// A snapshot can create the replica first. Gate both the greeting and
			// backfill on announced.
			sim, exists := st.sims[nick]
			if !exists {
				sim = new_sim(st, nick, grid.width, grid.height)
				st.sims[strings.clone(nick)] = sim
			}
			if !sim.announced {
				sim.announced = true
				send_own_to(st, nick, grid, tick, edit_seqs)
				append(&out, fmt.aprintf("%s joined", nick, allocator = allocator))
			}
		}

		gone := make([dynamic]string, context.temp_allocator)
		for nick in st.sims {
			if nick not_in seen {
				append(&gone, nick)
			}
		}
		for nick in gone {
			sim := st.sims[nick]
			free_sim(sim)
			// The two maps own separate key copies. Free dk last because nick
			// aliases it.
			if rk, rbuf := delete_key(&st.rx, nick); rbuf != nil {
				delete(rbuf^)
				free(rbuf)
				delete(rk)
			}
			dk, _ := delete_key(&st.sims, nick)
			append(&out, fmt.aprintf("%s left", nick, allocator = allocator))
			delete(dk)
		}

		if collision && !st.warned_collision {
			st.warned_collision = true
			append(
				&out,
				fmt.aprintf(
					"warning: nickname %s already in use in this room",
					st.nick,
					allocator = allocator,
				),
			)
		}
	}

	if st.join_mode && !st.alone_hint_shown {
		if st.peer_count == 0 {
			st.alone_elapsed += 1.0 // this block runs once per second
			if st.alone_elapsed >= 15.0 {
				st.alone_hint_shown = true
				append(
					&out,
					fmt.aprintf("no peers yet — check the room id", allocator = allocator),
				)
			}
		} else {
			st.alone_elapsed = 0
		}
	}

	// Adopt only changes that differ from both local and last synchronized
	// values.
	state_json := snap.state_json
	if state_json != "" {
		remote: Transport_Msg
		if json.unmarshal(
			   transmute([]u8)state_json,
			   &remote,
			   allocator = context.temp_allocator,
		   ) ==
		   nil {
			// Validate remote tempo here. Adoption bypasses the local clamp.
			in_range := remote.bpm >= bpm_min && remote.bpm <= bpm_max
			if in_range && remote.bpm != bpm && remote.bpm != st.last_synced_bpm {
				st.last_synced_bpm = remote.bpm
				res.bpm = remote.bpm
				append(&out, fmt.aprintf("bpm synced to %d", remote.bpm, allocator = allocator))
			}
			if remote.playing != playing && remote.playing != st.last_synced_playing {
				st.last_synced_playing = remote.playing
				res.playing = remote.playing
				res.flush_notes = !remote.playing
				append(
					&out,
					fmt.aprintf(
						"%s (synced)",
						"playing" if remote.playing else "paused",
						allocator = allocator,
					),
				)
			}
		}
	}
	res.statuses = out[:]
	return
}

// Hash modulus for the host’s peer palette.
TINT_COUNT :: 6

// FNV-1a over the nickname → stable index into the host's tint palette.
tint_from_name :: proc(name: string) -> int {
	h: u64 = 14695981039346656037
	for b in transmute([]u8)name {
		h ~= u64(b)
		h *= 1099511628211
	}
	return int(h % u64(TINT_COUNT))
}

@(private = "file")
new_sim :: proc(st: ^State, nick: string, w, h: int) -> ^Peer_Sim {
	sim := new(Peer_Sim)
	sim.grid = orca.make_grid(w, h)
	sim.marks = orca.make_marks(sim.grid)
	sim.seqs = make([]u64, w * h)
	sim.name = strings.clone(nick)
	sim.tint = tint_from_name(nick)
	sim.view_id = st.next_view_id
	st.next_view_id += 1
	return sim
}

@(private = "file")
free_sim :: proc(sim: ^Peer_Sim) {
	orca.destroy_grid(&sim.grid)
	delete(sim.marks)
	delete(sim.seqs)
	delete(sim.name)
	free(sim)
}

shutdown :: proc(st: ^State) {
	// Join the worker before releasing its queues or closing its pipe.
	worker_stop(st.worker)
	st.worker = nil
	for f in st.rx_batch {
		inbound_destroy(f)
	}
	delete(st.rx_batch)

	// Free the cloned keys with their values; the maps are torn down next.
	for nick, sim in st.sims {
		free_sim(sim)
		delete(nick)
	}
	delete(st.sims)
	for nick, buf in st.rx {
		delete(buf^)
		free(buf)
		delete(nick)
	}
	delete(st.rx)
	delete(st.room_name)
	delete(st.hash)
	delete(st.nick)
	if st.pipe != nil {
		// Rust waits for DEPARTURE_GRACE (750 ms) before closing.
		close(st.pipe)
	}
	st^ = {}
}

@(private = "file")
index_byte :: proc(s: []u8, b: u8) -> int {
	for v, i in s {
		if v == b {
			return i
		}
	}
	return -1
}
