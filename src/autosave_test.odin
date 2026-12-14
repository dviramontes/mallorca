#+build darwin
package main

import "core:fmt"
import "core:os"
import "core:testing"
import orca "core"

@(test)
test_empty_sketch :: proc(t: ^testing.T) {
	inputs := []string{"", "\n", "\r\n"}
	for input in inputs {
		grid, err := sketch_grid(transmute([]u8)input)
		defer orca.destroy_grid(&grid)
		testing.expect_value(t, err, orca.Parse_Error.None)
		testing.expect_value(t, grid.width, DEFAULT_W)
		testing.expect_value(t, grid.height, DEFAULT_H)
		for cell in grid.cells {
			testing.expect_value(t, cell, orca.EMPTY_GLYPH)
		}
	}

	_, err := sketch_grid(transmute([]u8)string("ABC\nDE\n"))
	testing.expect_value(t, err, orca.Parse_Error.Not_A_Rectangle)
}

@(test)
test_autosave_interval_and_playback :: proc(t: ^testing.T) {
	dir, err := os.make_directory_temp("", "mallorca-autosave-", context.temp_allocator)
	if err != nil {
		testing.expect(t, false, "could not create temporary directory")
		return
	}
	defer os.remove(dir)
	path := fmt.tprintf("%s/sketch.orca", dir)
	defer os.remove(path)
	app := App{grid = orca.make_grid(1, 1), file_name = path}
	defer orca.destroy_grid(&app.grid)
	defer delete(app.status_msg)
	app.grid.cells[0] = 'C'
	update_autosave(&app, 4.9)
	testing.expect(t, !os.exists(path), "must not save before five seconds")
	update_autosave(&app, 0.1)
	data, read_err := os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect(t, read_err == nil)
	testing.expect_value(t, string(data), "C\n")
	testing.expect_value(t, app.status_msg, "")

	app.playing = true
	app.grid.cells[0] = 'D'
	update_autosave(&app, 5)
	data, read_err = os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect(t, read_err == nil)
	testing.expect_value(t, string(data), "D\n")

	// A failed write must be visible and retried at the next interval.
	app.file_name = fmt.tprintf("%s/missing/sketch.orca", dir)
	update_autosave(&app, 5)
	testing.expect(t, app.status_msg != "")
	app.file_name = path
	app.grid.cells[0] = 'E'
	update_autosave(&app, 5)
	data, read_err = os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect(t, read_err == nil)
	testing.expect_value(t, string(data), "E\n")
}
