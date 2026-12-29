#+build darwin
package main

import orca "core"
import "core:net"
import "core:testing"
import "core:time"

@(test)
test_osc_encode :: proc(t: ^testing.T) {
	buf: [OSC_PACKET_MAX]u8
	ev := orca.Osc_Ints_Event {
		glyph = 'g',
		count = 2,
	}
	ev.numbers[0] = 1
	ev.numbers[1] = 35
	testing.expect_value(t, string(osc_encode(ev, &buf)), "/g\x00\x00,ii\x00\x00\x00\x00\x01\x00\x00\x00\x23")

	// Three tags fill the word, so the terminator needs a word of its own.
	ev.count = 3
	testing.expect_value(t, len(osc_encode(ev, &buf)), 4 + 8 + 12)

	ev.count = 0
	testing.expect_value(t, string(osc_encode(ev, &buf)), "/g\x00\x00,\x00\x00\x00")

	ev.count = orca.OSC_INT_COUNT
	testing.expect_value(t, len(osc_encode(ev, &buf)), OSC_PACKET_MAX)
}

@(test)
test_osc_operator_reaches_socket :: proc(t: ^testing.T) {
	receiver, bind_err := net.make_bound_udp_socket(net.IP4_Loopback, 0)
	testing.expect_value(t, bind_err, nil)
	defer net.close(receiver)
	net.set_option(receiver, .Receive_Timeout, 2 * time.Second)
	endpoint, _ := net.bound_endpoint(receiver)

	source := "D8.....\n*=g3a0z\n"
	grid, _ := orca.parse_field(transmute([]u8)source, context.temp_allocator)
	app := App {
		grid  = grid,
		marks = orca.make_marks(grid, context.temp_allocator),
		udp   = udp_init(osc_port = endpoint.port),
	}
	defer udp_shutdown(&app.udp)
	defer delete(app.events)
	defer delete(app.programs)
	defer delete(app.sus)
	step_tick(&app)

	buf: [64]u8
	n, _, err := net.recv_udp(receiver, buf[:])
	testing.expect_value(t, err, nil)
	testing.expect_value(
		t,
		string(buf[:n]),
		"/g\x00\x00,iii\x00\x00\x00\x00\x00\x00\x00\x0a\x00\x00\x00\x00\x00\x00\x00\x23",
	)
}

@(test)
test_grain_cloud_messages :: proc(t: ^testing.T) {
	// A copy of the original sketches/grain/grain.orca clouds, so editing the sketch is safe.
	source :=
		".D4..4Cz.......\n" +
		".*=g80h0jkcz4..\n" +
		"...............\n" +
		".......8C4.....\n" +
		".D8.....04Tcfjo\n" +
		".*=g81h0mpcr8..\n"
	grid, err := orca.parse_field(transmute([]u8)source, context.temp_allocator)
	testing.expect_value(t, err, orca.Parse_Error.None)
	marks := orca.make_marks(grid, context.temp_allocator)
	events := make([dynamic]orca.Event, context.temp_allocator)

	// Position advances every four frames. The melody advances every eight.
	expected := [?][2][8]u8 {
		0 = {{0, 0, 0, 19, 20, 12, 35, 4}, {1, 17, 0, 22, 25, 12, 27, 8}},
		1 = {{0, 2, 0, 19, 20, 12, 35, 4}, {1, 17, 0, 22, 25, 15, 27, 8}},
	}
	for tick in uint(0) ..< 16 {
		orca.run_tick(grid, marks, tick, 0, &events)
		if tick % 8 != 0 {
			testing.expect_value(t, len(events), 1 if tick % 4 == 0 else 0)
			continue
		}
		testing.expect_value(t, len(events), 2)
		for ev, i in events {
			osc := ev.(orca.Osc_Ints_Event)
			testing.expect_value(t, osc.glyph, u8('g'))
			testing.expect_value(t, osc.count, u8(8))
			for want, j in expected[tick / 8][i] {
				testing.expect_value(t, osc.numbers[j], want)
			}
		}
	}
}
