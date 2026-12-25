#+build darwin
package main

import orca "core"
import "core:testing"

@(test)
test_program_outline :: proc(t: ^testing.T) {
	// L-shaped group in a 2x2 grid.
	cells := [4]Program_Cell{.Active, .Empty, .Active, .Source}
	testing.expect_value(t, program_edges(cells[:], 2, 0), Program_Edges{.Top, .Left, .Right})
	testing.expect_value(t, program_edges(cells[:], 2, 2), Program_Edges{.Left, .Bottom})
	testing.expect_value(t, program_edges(cells[:], 2, 3), Program_Edges{.Top, .Right, .Bottom})
}

@(test)
test_program_midi_between_beats :: proc(t: ^testing.T) {
	source := "1D4.........\n..:23Dc1.1C4\n"
	grid, _ := orca.parse_field(transmute([]u8)source, context.temp_allocator)
	app := App {
		grid  = grid,
		marks = orca.make_marks(grid, context.temp_allocator),
		dirty = true,
	}
	defer delete(app.programs)
	defer delete(app.events)
	defer delete(app.sus)

	update_sim(&app)
	testing.expect_value(t, app.programs[1], Program_Cell.Idle)
	for tick in 0 ..< 2 {
		step_tick(&app)
		testing.expect_value(t, len(app.events), 1 - tick)
		testing.expect_value(t, app.programs[14], Program_Cell.Source)
		for i in 0 ..< 3 {
			testing.expect_value(t, app.programs[i], Program_Cell.Active)
		}
		for i in 15 ..< 20 {
			testing.expect_value(t, app.programs[i], Program_Cell.Active)
		}
		testing.expect_value(t, app.programs[13], Program_Cell.Active)
		testing.expect_value(t, app.programs[22], Program_Cell.Idle)
	}
	app.dirty = true
	update_sim(&app)
	testing.expect_value(t, app.programs[14], Program_Cell.Idle)
}

@(test)
test_program_event_sources :: proc(t: ^testing.T) {
	inputs := []string{";abc*", "%23Dc1", "!123", "?123", "=a1a", ";", ":23D01"}
	for input, i in inputs {
		grid := orca.make_grid(len(input), 2, allocator = context.temp_allocator)
		copy(grid.cells, transmute([]u8)input)
		grid.cells[grid.width] = '*'
		app := App {
			grid  = grid,
			marks = orca.make_marks(grid, context.temp_allocator),
		}
		defer delete(app.events)
		defer delete(app.programs)
		defer delete(app.sus)
		step_tick(&app)
		expected := Program_Cell.Source if i < 4 else Program_Cell.Idle
		testing.expect_value(t, app.programs[0], expected)
	}
}

@(test)
test_program_diagonal_and_row_wrap :: proc(t: ^testing.T) {
	source := ".;a\n1..\n"
	grid, _ := orca.parse_field(transmute([]u8)source, context.temp_allocator)
	app := App {
		grid  = grid,
		marks = orca.make_marks(grid, context.temp_allocator),
	}
	defer delete(app.programs)
	app.marks[1] = {.Emitted}
	update_programs(&app, true)
	testing.expect_value(t, app.programs[2], Program_Cell.Active)
	testing.expect_value(t, app.programs[3], Program_Cell.Idle)
}
