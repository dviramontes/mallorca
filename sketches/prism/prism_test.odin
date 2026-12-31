package main

import orca "../../src/core"
import "core:os"
import "core:testing"

encode_osc_ints :: proc(glyph: u8, vals: []i32, buf: []u8) -> []u8 {
	for i in 0 ..< len(buf) {
		buf[i] = 0
	}
	buf[0] = '/'
	buf[1] = glyph
	buf[4] = ','
	for i in 0 ..< len(vals) {
		buf[5 + i] = 'i'
	}
	at := 4 + (len(vals) + 2 + 3) / 4 * 4
	for v in vals {
		u := u32(v)
		buf[at + 0] = u8(u >> 24)
		buf[at + 1] = u8(u >> 16)
		buf[at + 2] = u8(u >> 8)
		buf[at + 3] = u8(u)
		at += 4
	}
	return buf[:at]
}

encode_osc_floats :: proc(glyph: u8, vals: []f32, buf: []u8) -> []u8 {
	for i in 0 ..< len(buf) {
		buf[i] = 0
	}
	buf[0] = '/'
	buf[1] = glyph
	buf[4] = ','
	for i in 0 ..< len(vals) {
		buf[5 + i] = 'f'
	}
	at := 4 + (len(vals) + 2 + 3) / 4 * 4
	for v in vals {
		u := transmute(u32)v
		buf[at + 0] = u8(u >> 24)
		buf[at + 1] = u8(u >> 16)
		buf[at + 2] = u8(u >> 8)
		buf[at + 3] = u8(u)
		at += 4
	}
	return buf[:at]
}

@(test)
test_parse_osc_messages :: proc(t: ^testing.T) {
	buf: [64]u8

	pkt_s := encode_osc_ints('s', {2, 1, 3, 8}, buf[:])
	msg_s, is_orca_s, ok_s := parse_osc(pkt_s)
	testing.expect(t, ok_s && is_orca_s)
	testing.expect_value(t, msg_s.path, u8('s'))
	testing.expect_value(t, msg_s.ints[0], i32(2))
	testing.expect_value(t, msg_s.ints[1], i32(1))
	testing.expect_value(t, msg_s.ints[2], i32(3))
	testing.expect_value(t, msg_s.ints[3], i32(8))

	pkt_t := encode_osc_ints('t', {1, 2, 5, 11}, buf[:])
	msg_t, is_orca_t, ok_t := parse_osc(pkt_t)
	testing.expect(t, ok_t && is_orca_t)
	testing.expect_value(t, msg_t.path, u8('t'))
	testing.expect_value(t, msg_t.ints[2], i32(5))
	testing.expect_value(t, msg_t.ints[3], i32(11))

	pkt_l := encode_osc_ints('l', {35, 18, 18, 12}, buf[:])
	msg_l, is_orca_l, ok_l := parse_osc(pkt_l)
	testing.expect(t, ok_l && is_orca_l)
	testing.expect_value(t, msg_l.path, u8('l'))
	testing.expect_value(t, msg_l.ints[0], i32(35))

	pkt_a := encode_osc_floats('a', {0.5, 0.25, 0.4, 0.75}, buf[:])
	msg_a, is_orca_a, ok_a := parse_osc(pkt_a)
	testing.expect(t, ok_a && !is_orca_a)
	testing.expect_value(t, msg_a.path, u8('a'))
	testing.expect_value(t, msg_a.floats[0], f32(0.5))
	testing.expect_value(t, msg_a.floats[3], f32(0.75))
}

@(test)
test_prism_orca_4x4_sequencer :: proc(t: ^testing.T) {
	data, err := os.read_entire_file("sketches/prism/prism.orca", context.allocator)
	testing.expect(t, err == nil)
	defer delete(data)

	grid, parse_err := orca.parse_field(data)
	testing.expect(t, parse_err == .None)
	defer orca.destroy_grid(&grid)

	marks := make([]orca.Mark, grid.width * grid.height)
	defer delete(marks)
	events := make([dynamic]orca.Event)
	defer delete(events)

	expected_notes := [16]u8{1, 0, 5, 0, 3, 0, 8, 0, 5, 0, 10, 0, 8, 3, 1, 0}
	expected_bands := [16]u8{0, 1, 2, 3, 1, 2, 3, 4, 2, 3, 4, 0, 4, 3, 2, 1}
	expected_top_notes := [16]u8{1, 4, 7, 10, 3, 6, 9, 12, 5, 0, 8, 11, 7, 4, 2, 0}
	expected_top_bands := [16]u8{0, 2, 4, 6, 1, 3, 5, 0, 2, 4, 6, 1, 5, 3, 1, 0}

	step_count := 0
	top_count := 0
	light_count := 0

	for tick in uint(0) ..< 32 {
		orca.run_tick(grid, marks, tick, 0, &events)
		for ev in events {
			if osc, is_osc := ev.(orca.Osc_Ints_Event); is_osc {
				if osc.glyph == 's' {
					testing.expect_value(t, osc.count, u8(4))
					testing.expect_value(t, osc.numbers[0], u8(step_count % 4))
					testing.expect_value(t, osc.numbers[1], u8(step_count / 4))
					testing.expect_value(t, osc.numbers[2], expected_bands[step_count])
					testing.expect_value(t, osc.numbers[3], expected_notes[step_count])
					step_count += 1
				} else if osc.glyph == 't' {
					testing.expect_value(t, osc.count, u8(4))
					testing.expect_value(t, osc.numbers[0], u8(top_count % 4))
					testing.expect_value(t, osc.numbers[1], u8(top_count / 4))
					testing.expect_value(t, osc.numbers[2], expected_top_bands[top_count])
					testing.expect_value(t, osc.numbers[3], expected_top_notes[top_count])
					top_count += 1
				} else if osc.glyph == 'l' {
					testing.expect_value(t, osc.count, u8(4))
					testing.expect(t, osc.numbers[0] >= 26)
					light_count += 1
				}
			}
		}
	}

	testing.expect_value(t, step_count, 16)
	testing.expect_value(t, top_count, 16)
	testing.expect_value(t, light_count, 16)
}
