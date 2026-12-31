package main

import "core:fmt"
import "core:net"
import "core:sync"
import "core:time"

Message :: struct {
	path:    u8,
	count:   int,
	ints:    [8]i32,
	floats:  [8]f32,
	arrived: time.Tick,
}

Inbox :: struct {
	slots:   [256]Message,
	written: int,
	read:    int,
}

inbox_push :: proc(inbox: ^Inbox, message: Message) -> bool {
	written := sync.atomic_load_explicit(&inbox.written, .Relaxed)
	if written - sync.atomic_load_explicit(&inbox.read, .Acquire) >= len(inbox.slots) {
		return false
	}
	inbox.slots[written % len(inbox.slots)] = message
	sync.atomic_store_explicit(&inbox.written, written + 1, .Release)
	return true
}

inbox_pop :: proc(inbox: ^Inbox) -> (message: Message, ok: bool) {
	read := sync.atomic_load_explicit(&inbox.read, .Relaxed)
	if read == sync.atomic_load_explicit(&inbox.written, .Acquire) {
		return
	}
	message = inbox.slots[read % len(inbox.slots)]
	sync.atomic_store_explicit(&inbox.read, read + 1, .Release)
	return message, true
}

osc_string :: proc(data: []u8, at: int) -> (text: []u8, next: int, ok: bool) {
	for i in at ..< len(data) {
		if data[i] == 0 {
			return data[at:i], i / 4 * 4 + 4, true
		}
	}
	return
}

parse_osc :: proc(data: []u8) -> (message: Message, is_orca: bool, ok: bool) {
	path, tags_at := osc_string(data, 0) or_return
	tags, values_at := osc_string(data, tags_at) or_return
	if len(path) != 2 || path[0] != '/' || len(tags) < 1 || tags[0] != ',' {
		return
	}
	message.path = path[1]
	message.count = len(tags) - 1
	if message.count > len(message.ints) || len(data) < values_at + message.count * 4 {
		return
	}
	for tag, i in tags[1:] {
		b := data[values_at + i * 4:]
		raw := u32(b[0]) << 24 | u32(b[1]) << 16 | u32(b[2]) << 8 | u32(b[3])
		switch tag {
		case 'i':
			v := clamp(i32(raw), 0, 35)
			message.ints[i] = v
			message.floats[i] = f32(v)
		case 'f':
			f := transmute(f32)raw
			message.floats[i] = f
			message.ints[i] = i32(f)
		case:
			return
		}
	}
	switch message.path {
	case 's', 't':
		ok = message.count == 4
		is_orca = ok
	case 'l':
		ok = message.count == 4
		is_orca = ok
	case 'd':
		ok = message.count == 1
		is_orca = ok
	case 'c':
		ok = message.count == 3 || message.count == 4
		is_orca = ok
	case 'a':
		ok = message.count >= 4
	}
	return
}

Listener :: struct {
	socket:    net.UDP_Socket,
	sc_target: net.Endpoint,
	inbox:     ^Inbox,
}

listen :: proc(listener: ^Listener) {
	data: [2048]u8
	warnings := 0
	for {
		size, _, err := net.recv_udp(listener.socket, data[:])
		if err != nil {
			time.sleep(10 * time.Millisecond)
			continue
		}
		packet := data[:size]
		message, is_orca, ok := parse_osc(packet)
		if ok {
			message.arrived = time.tick_now()
			inbox_push(listener.inbox, message)
			if is_orca && listener.sc_target.port > 0 {
				_, _ = net.send_udp(listener.socket, packet, listener.sc_target)
			}
		} else if warnings < 20 {
			warnings += 1
			fmt.printfln("ignored: %q", string(data[:min(size, 40)]))
		}
	}
}
