#+build darwin
package p2p

import "core:c"
import "core:mem"
import "core:strings"

foreign import fofoca_ffi {"../../fofoca/lib/libfofoca_ffi.a", "system:Security.framework", "system:SystemConfiguration.framework", "system:CoreWLAN.framework", "system:SecurityFoundation.framework", "system:Foundation.framework", "system:CoreFoundation.framework", "system:objc", "system:iconv"}

Pipe :: struct {}

Opts :: struct {
	mesh:      cstring,
	topic:     cstring,
	nick:      cstring,
	name:      cstring,
	is_public: c.int,
	mdns:      c.int,
	dht:       c.int,
	relay:     c.int,
	max_peers: c.size_t,
}

Frame :: struct {
	nick:     [64]u8,
	directed: c.int,
	eof:      c.int,
	len:      c.size_t,
}

@(default_calling_convention = "c")
foreign fofoca_ffi {
	@(link_name = "fofoca_open")
	open :: proc(opts: ^Opts) -> ^Pipe ---
	// The pipe owns the ID, name and nickname strings until close.
	@(link_name = "fofoca_id")
	id :: proc(h: ^Pipe) -> cstring ---
	@(link_name = "fofoca_name")
	name :: proc(h: ^Pipe) -> cstring ---
	@(link_name = "fofoca_nickname")
	nickname :: proc(h: ^Pipe) -> cstring ---
	@(link_name = "fofoca_recv")
	recv :: proc(h: ^Pipe, buf: [^]u8, cap: c.size_t, timeout_ms: c.int, frame: ^Frame) -> c.long ---
	@(link_name = "fofoca_send")
	send :: proc(h: ^Pipe, to: cstring, buf: [^]u8, len: c.size_t) -> c.long ---
	@(link_name = "fofoca_send_eof")
	send_eof :: proc(h: ^Pipe, to: cstring) -> c.long ---
	@(link_name = "fofoca_peers_json")
	peers_json :: proc(h: ^Pipe, buf: [^]u8, cap: c.size_t) -> c.long ---
	@(link_name = "fofoca_state_json")
	state_json :: proc(h: ^Pipe, buf: [^]u8, cap: c.size_t) -> c.long ---
	@(link_name = "fofoca_state_merge")
	state_merge :: proc(h: ^Pipe, merge_json: cstring) -> c.long ---
	@(link_name = "fofoca_peer_count")
	peer_count :: proc(h: ^Pipe) -> c.long ---
	@(link_name = "fofoca_max_chunk")
	max_chunk :: proc(h: ^Pipe) -> c.size_t ---
	@(link_name = "fofoca_close")
	close :: proc(h: ^Pipe) ---
	@(link_name = "fofoca_last_error")
	last_error :: proc() -> cstring ---
	@(link_name = "fofoca_version")
	version :: proc() -> cstring ---
}

DEFAULT_MAX_PEERS :: 64

@(private = "file")
sized_json :: proc(
	h: ^Pipe,
	fn: proc "c" (h: ^Pipe, buf: [^]u8, cap: c.size_t) -> c.long,
	allocator: mem.Allocator,
) -> string {
	cap_hint := 0
	for _ in 0 ..< 4 {
		needed := fn(h, nil, 0)
		if needed <= 0 {
			return ""
		}
		// Reserve one byte for NUL and allow for growth between calls.
		ncap := max(int(needed) + 1 + 64, cap_hint)
		buf := make([]u8, ncap, allocator)
		n := fn(h, raw_data(buf), c.size_t(len(buf)))
		if n <= 0 {
			return ""
		}
		if int(n) < len(buf) {
			return string(buf[:n])
		}
		// If the document outgrew the buffer, copy_out returned its length without writing.
		cap_hint = int(n) + 1 + 64
	}
	return ""
}

peers_json_string :: proc(h: ^Pipe, allocator: mem.Allocator) -> string {
	return sized_json(h, peers_json, allocator)
}

state_json_string :: proc(h: ^Pipe, allocator: mem.Allocator) -> string {
	return sized_json(h, state_json, allocator)
}

clone_cstring :: proc(s: cstring, allocator := context.allocator) -> string {
	if s == nil {
		return ""
	}
	out, _ := strings.clone_from_cstring(s, allocator)
	return out
}

// Read the thread-local error on the thread that made the failing call.
last_error_string :: proc(allocator := context.temp_allocator) -> string {
	return clone_cstring(last_error(), allocator)
}
