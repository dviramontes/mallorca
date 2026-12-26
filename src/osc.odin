package main

import orca "core"
import "core:fmt"
import "core:net"

// sclang listens here by default.
OSC_DEFAULT_PORT :: 57120

// Address, type tags and one 4-byte integer per value, each padded to 4 bytes.
OSC_PACKET_MAX :: 4 + (orca.OSC_INT_COUNT + 2 + 3) / 4 * 4 + orca.OSC_INT_COUNT * 4

// Matches Orca-c: the path is a slash and one glyph, and every value is an int32.
osc_encode :: proc(ev: orca.Osc_Ints_Event, buf: ^[OSC_PACKET_MAX]u8) -> []u8 {
	buf^ = {}
	count := min(int(ev.count), orca.OSC_INT_COUNT)
	buf[0] = '/'
	buf[1] = ev.glyph
	buf[4] = ','
	for i in 0 ..< count {
		buf[5 + i] = 'i'
	}
	// The tag string needs at least one terminating zero before its padding.
	at := 4 + (count + 2 + 3) / 4 * 4
	for i in 0 ..< count {
		// Values are at most 35, so only the last big-endian byte is nonzero.
		buf[at + 3] = ev.numbers[i]
		at += 4
	}
	return buf[:at]
}

osc_send :: proc(out: ^Udp_Output, ev: orca.Osc_Ints_Event) {
	if !out.ok {
		return
	}
	buf: [OSC_PACKET_MAX]u8
	packet := osc_encode(ev, &buf)
	if _, err := net.send_udp(out.socket, packet, out.osc_target); err != nil {
		fmt.eprintfln("osc: send to 127.0.0.1:%d failed: %v", out.osc_target.port, err)
		return
	}
	if out.debug {
		numbers := ev.numbers
		fmt.eprintfln(
			"osc tx to 127.0.0.1:%d: /%c %v",
			out.osc_target.port,
			rune(ev.glyph),
			numbers[:int(ev.count)],
		)
	}
}
