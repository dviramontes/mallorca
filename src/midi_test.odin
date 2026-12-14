#+build darwin
package main

import orca "core"
import "core:testing"

@(test)
test_midi_channel_targets :: proc(t: ^testing.T) {
	targets, count := midi_channel_targets(0)
	testing.expect_value(t, count, 16)
	for channel in u8(0) ..< 16 {
		testing.expect_value(t, targets[channel], channel)
	}

	targets, count = midi_channel_targets(1)
	testing.expect_value(t, count, 1)
	testing.expect_value(t, targets[0], u8(0))

	targets, count = midi_channel_targets(2)
	testing.expect_value(t, count, 1)
	testing.expect_value(t, targets[0], u8(1))

	targets, count = midi_channel_targets(15)
	testing.expect_value(t, count, 1)
	testing.expect_value(t, targets[0], u8(14))
}

@(test)
test_midi_note_lifetime :: proc(t: ^testing.T) {
	// Keep MIDI closed to exercise the scheduler without sending hardware events.
	source := "1D4......\n..:23Dc1.\n"
	grid, _ := orca.parse_field(transmute([]u8)source, context.temp_allocator)
	app := App {
		grid  = grid,
		marks = orca.make_marks(grid, context.temp_allocator),
	}
	defer delete(app.events)
	defer delete(app.sus)

	testing.expect_value(t, frame_seconds(120), f32(0.125))
	for tick in 0 ..< 5 {
		step_tick(&app)
		if tick == 0 || tick == 4 {
			testing.expect_value(t, len(app.sus), 1)
			if len(app.sus) == 1 {
				testing.expect_value(t, app.sus[0], Sus_Note{channel = 2, note = 38, frames = 1})
			}
		} else {
			testing.expect_value(t, len(app.sus), 0)
		}
	}
}
