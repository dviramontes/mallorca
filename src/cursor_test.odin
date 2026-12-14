#+build darwin
package main

import "core:testing"

@(test)
test_click_cell_then_type :: proc(t: ^testing.T) {
	cells := [6]u8{'a', 'b', 'c', 'd', 'e', 'f'}
	app := App {
		grid = {width = 3, height = 2, cells = cells[:]},
		sel_active = true,
		blink = BLINK_INTERVAL,
	}
	defer clear_undo(&app)
	layout := Layout {
		origin_x = 20,
		origin_y = 30,
		cell_w   = 10,
		cell_h   = 16,
	}

	click_cell(&app, layout, {19, 30})
	click_cell(&app, layout, {50, 30})
	click_cell(&app, layout, {20, 62})
	testing.expect(t, app.sel_active && app.cursor_x == 0 && app.cursor_y == 0)

	click_cell(&app, layout, {35, 46})
	testing.expect(t, !app.sel_active && cursor_visible(&app))
	testing.expect_value(t, string(cells[:]), "abcdef")
	testing.expect_value(t, len(app.undo), 0)
	put_glyph(&app, 'X')
	testing.expect_value(t, string(cells[:]), "abcdXf")
	testing.expect_value(t, len(app.undo), 1)
}
