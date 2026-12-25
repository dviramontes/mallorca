#+build darwin
package p2p

import "core:c"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

RECV_TIMEOUT_MS :: 16

ROSTER_PERIOD :: time.Second

INBOX_CAP :: 1024
OUTBOX_CAP :: 1024

RECV_BUF :: 65536

Inbound :: struct {
	nick:  string,
	eof:   bool,
	bytes: []u8,
}

Send_Req :: struct {
	to:      string,
	payload: []u8,
}

Merge_Req :: struct {
	json: string,
}

Request :: union {
	Send_Req,
	Merge_Req,
}

Roster_Snapshot :: struct {
	generation: u64,
	peer_count: int,
	peers_json: string,
	state_json: string,
}

Worker :: struct {
	pipe:        ^Pipe,
	thread:      ^thread.Thread,
	running:     bool,
	in_mu:       sync.Mutex,
	inbox:       [dynamic]Inbound,
	in_dropped:  u64,
	out_mu:      sync.Mutex,
	outbox:      [dynamic]Request,
	out_dropped: u64,
	ros_mu:      sync.Mutex,
	roster:      Roster_Snapshot,
	err_mu:      sync.Mutex,
	last_err:    string,
}

inbound_destroy :: proc(f: Inbound) {
	delete(f.nick)
	delete(f.bytes)
}

request_destroy :: proc(r: Request) {
	switch v in r {
	case Send_Req:
		delete(v.to)
		delete(v.payload)
	case Merge_Req:
		delete(v.json)
	}
}

// Until worker_stop joins the thread, only the worker may use the pipe.
// Rust recv borrows it mutably and can block the render thread.
worker_start :: proc(pipe: ^Pipe) -> ^Worker {
	w := new(Worker)
	w.pipe = pipe
	w.running = true
	w.inbox = make([dynamic]Inbound, 0, 32)
	w.outbox = make([dynamic]Request, 0, 32)

	t := thread.create(worker_proc)
	t.data = w
	w.thread = t
	thread.start(t)
	return w
}

worker_stop :: proc(w: ^Worker) {
	if w == nil {
		return
	}
	sync.atomic_store(&w.running, false)
	if w.thread != nil {
		thread.join(w.thread)
		thread.destroy(w.thread)
		w.thread = nil
	}
	for f in w.inbox {
		inbound_destroy(f)
	}
	delete(w.inbox)
	for r in w.outbox {
		request_destroy(r)
	}
	delete(w.outbox)
	delete(w.roster.peers_json)
	delete(w.roster.state_json)
	delete(w.last_err)
	free(w)
}

// The queue takes ownership even on failure. A full queue frees the request.
worker_enqueue :: proc(w: ^Worker, req: Request) -> bool {
	sync.mutex_lock(&w.out_mu)
	defer sync.mutex_unlock(&w.out_mu)
	if len(w.outbox) >= OUTBOX_CAP {
		w.out_dropped += 1
		request_destroy(req)
		return false
	}
	append(&w.outbox, req)
	return true
}

// The caller must release each drained frame with inbound_destroy.
worker_drain_inbox :: proc(w: ^Worker, dst: ^[dynamic]Inbound) {
	clear(dst)
	sync.mutex_lock(&w.in_mu)
	w.inbox, dst^ = dst^, w.inbox
	sync.mutex_unlock(&w.in_mu)
}

// The caller owns both JSON strings in a fresh snapshot.
worker_take_roster :: proc(w: ^Worker, last_gen: u64) -> (snap: Roster_Snapshot, ok: bool) {
	sync.mutex_lock(&w.ros_mu)
	defer sync.mutex_unlock(&w.ros_mu)
	if w.roster.generation == last_gen {
		return {}, false
	}
	snap = w.roster
	w.roster.peers_json = ""
	w.roster.state_json = ""
	return snap, true
}

worker_take_error :: proc(w: ^Worker) -> string {
	sync.mutex_lock(&w.err_mu)
	defer sync.mutex_unlock(&w.err_mu)
	msg := w.last_err
	w.last_err = ""
	return msg
}

worker_drops :: proc(w: ^Worker) -> (inbox: u64, outbox: u64) {
	sync.mutex_lock(&w.in_mu)
	inbox = w.in_dropped
	sync.mutex_unlock(&w.in_mu)
	sync.mutex_lock(&w.out_mu)
	outbox = w.out_dropped
	sync.mutex_unlock(&w.out_mu)
	return
}

@(private = "file")
worker_fail :: proc(w: ^Worker) {
	msg := last_error_string(context.allocator)
	sync.mutex_lock(&w.err_mu)
	delete(w.last_err)
	w.last_err = msg
	sync.mutex_unlock(&w.err_mu)
}

@(private = "file")
worker_publish_roster :: proc(w: ^Worker, peer_count: int, peers, state: string) {
	sync.mutex_lock(&w.ros_mu)
	defer sync.mutex_unlock(&w.ros_mu)
	delete(w.roster.peers_json)
	delete(w.roster.state_json)
	w.roster.generation += 1
	w.roster.peer_count = peer_count
	w.roster.peers_json = peers
	w.roster.state_json = state
}

@(private = "file")
worker_proc :: proc(t: ^thread.Thread) {
	w := (^Worker)(t.data)
	buf := make([]u8, RECV_BUF)
	defer delete(buf)
	pending := make([dynamic]Request, 0, 32)
	defer delete(pending)

	last_roster := time.tick_now()
	due := true

	for sync.atomic_load(&w.running) {
		worker_run_outbox(w, &pending)

		if due || time.tick_since(last_roster) >= ROSTER_PERIOD {
			due = false
			last_roster = time.tick_now()
			count := int(peer_count(w.pipe))
			// The render thread may read these strings after the worker resets its temporary arena.
			peers := peers_json_string(w.pipe, context.allocator)
			state := state_json_string(w.pipe, context.allocator)
			worker_publish_roster(w, count, peers, state)
		}

		frame: Frame
		n := recv(w.pipe, raw_data(buf), c.size_t(len(buf)), RECV_TIMEOUT_MS, &frame)
		switch {
		case n > 0:
			worker_push_frame(w, &frame, buf)
		case n < 0:
			worker_fail(w)
		}

		free_all(context.temp_allocator)
	}
}

@(private = "file")
worker_run_outbox :: proc(w: ^Worker, pending: ^[dynamic]Request) {
	clear(pending)
	sync.mutex_lock(&w.out_mu)
	w.outbox, pending^ = pending^, w.outbox
	sync.mutex_unlock(&w.out_mu)

	for req in pending {
		failed := false
		switch v in req {
		case Send_Req:
			to_c: cstring = nil
			if v.to != "" {
				to_c = strings.clone_to_cstring(v.to, context.temp_allocator)
			}
			failed = send(w.pipe, to_c, raw_data(v.payload), c.size_t(len(v.payload))) < 0
		case Merge_Req:
			cstr := strings.clone_to_cstring(v.json, context.temp_allocator)
			failed = state_merge(w.pipe, cstr) < 0
		}
		if failed {
			worker_fail(w)
		}
		request_destroy(req)
	}
	clear(pending)
}

@(private = "file")
worker_push_frame :: proc(w: ^Worker, frame: ^Frame, buf: []u8) {
	flen := min(int(frame.len), len(buf))
	nick := strings.clone(frame_nick(frame))
	bytes := make([]u8, flen)
	copy(bytes, buf[:flen])

	sync.mutex_lock(&w.in_mu)
	defer sync.mutex_unlock(&w.in_mu)
	if len(w.inbox) >= INBOX_CAP {
		w.in_dropped += 1
		delete(nick)
		delete(bytes)
		return
	}
	append(&w.inbox, Inbound{nick = nick, eof = frame.eof != 0, bytes = bytes})
}

frame_nick :: proc(frame: ^Frame) -> string {
	n := 0
	for n < len(frame.nick) && frame.nick[n] != 0 {
		n += 1
	}
	return string(frame.nick[:n])
}
