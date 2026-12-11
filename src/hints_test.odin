#+build darwin
package main

import orca "core"
import "core:fmt"
import "core:strings"
import "core:testing"

@(test)
test_midi_hint_stays_visible_on_bang :: proc(t: ^testing.T) {
	source := "1D4......\n.*:23Dc1.\n.........\n"
	grid, _ := orca.parse_field(transmute([]u8)source, context.temp_allocator)
	marks := orca.make_marks(grid, context.temp_allocator)
	events := make([dynamic]orca.Event, context.temp_allocator)
	for tick in uint(0) ..< 8 {
		orca.run_tick(grid, marks, tick, 0, &events)
		hint, is_argument := cell_hint(grid, marks, 6, 1)
		testing.expect(t, is_argument)
		testing.expect(
			t,
			strings.has_prefix(hint, "midi (note): velocity:"),
			fmt.tprintf("tick %d: %q", tick, hint),
		)
		name, operator_is_argument := cell_hint(grid, marks, 2, 1)
		testing.expect_value(t, name, "midi (note): : channel octave note velocity length")
		testing.expect(t, !operator_is_argument)
	}
}

@(test)
test_event_hints_ignore_self_trigger_marks :: proc(t: ^testing.T) {
	payloads := []string{":23Cf1.", "%23Cf1.", "!21f...", "?2ff...", "=a1f...", ";abc..."}
	for payload in payloads {
		source := fmt.tprintf("1D4......\n.*%s\n.........\n", payload)
		grid, err := orca.parse_field(transmute([]u8)source, context.temp_allocator)
		testing.expect_value(t, err, orca.Parse_Error.None)
		marks := orca.make_marks(grid, context.temp_allocator)
		orca.preview_marks(grid, marks, 1, 0)
		expected, _ := cell_hint(grid, marks, 3, 1)
		testing.expect(t, expected != "")
		events := make([dynamic]orca.Event, context.temp_allocator)
		for tick in uint(0) ..< 8 {
			orca.run_tick(grid, marks, tick, 0, &events)
			hint, is_argument := cell_hint(grid, marks, 3, 1)
			testing.expect_value(t, hint, expected)
			testing.expect(t, is_argument)
		}
	}
}

@(test)
test_argument_hints :: proc(t: ^testing.T) {
	cases := [?]struct {
		text: string,
		x, y: int,
		want: string,
	} {
		{"123GCFG\n.......\n", 0, 0, "generator: x:"},
		{"123GCFG\n.......\n", 1, 0, "generator: y: destination rows below (0 = next row)"},
		{"123GCFG\n.......\n", 2, 0, "generator: length:"},
		{"123GCFG\n.......\n", 4, 0, "generator: source 1:"},
		{"123GCFG\n.......\n", 6, 0, "generator: source 3:"},
		{"123GCFG\n.......\n", 3, 0, "generator"},
		{"..1g5..\n.......\n", 1, 0, "generator (bang): y:"},
		{":23Cf1.\n.......\n", 1, 0, "midi (note): channel:"},
		{":23Cf1.\n.......\n", 2, 0, "midi (note): octave:"},
		{":23Cf1.\n.......\n", 3, 0, "midi (note): note:"},
		{":23Cf1.\n.......\n", 4, 0, "midi (note): velocity:"},
		{":23....\n.......\n", 5, 0, "midi (note): length:"},
		{"1D4....\n.......\n", 0, 0, "delay: rate:"},
		{"5U8....\n.......\n", 2, 0, "euclid: max:"},
		{"03TCDE.\n.......\n", 5, 0, "track: step 3:"},
		{".......\n.......\n", 4, 0, ""},
		{"#123G..\n.......\n", 2, 0, ""},
		{"123GCFG\n.......\n", -1, 0, ""},
		{"123GCFG\n.......\n", 7, 0, ""},
	}
	for c in cases {
		grid, err := orca.parse_field(transmute([]u8)c.text, context.temp_allocator)
		testing.expect_value(t, err, orca.Parse_Error.None)
		marks := orca.make_marks(grid, context.temp_allocator)
		orca.preview_marks(grid, marks, 1, 0)
		hint, _ := cell_hint(grid, marks, c.x, c.y)
		if c.want == "" {
			testing.expect_value(t, hint, "")
		} else {
			testing.expect(
				t,
				strings.has_prefix(hint, c.want),
				fmt.tprintf("wanted %q, got %q", c.want, hint),
			)
		}
		// Inspection must not advance or rewrite the sketch.
		testing.expect_value(t, string(orca.serialize_field(grid, context.temp_allocator)), c.text)
	}
}
