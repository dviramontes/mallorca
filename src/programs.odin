package main

import k2 "../karl2d"
import orca "core"

PROGRAM_IDLE :: k2.Color{0x1c, 0x1c, 0x21, 0xff}
PROGRAM_ACTIVE :: k2.Color{0x27, 0x27, 0x2c, 0xff}

Program_Cell :: enum u8 {
	Empty,
	Idle,
	Active,
	Source,
}

// Only emitting operators remember activity between ticks. Rebuild their
// connected groups so moving glyphs cannot leave a trail of active cells.
update_programs :: proc(app: ^App, live: bool) {
	grid := app.grid
	w := grid.width
	resize(&app.programs, len(grid.cells))
	cells := app.programs[:]
	pending := make([dynamic]int, context.temp_allocator)
	for g, i in grid.cells {
		m := app.marks[i]
		was_source := !app.dirty && cells[i] == .Source
		cells[i] = .Empty
		// Resting outputs and gaps inside sequences still belong to the machine.
		if g == orca.EMPTY_GLYPH && (.Lock not_in m || .Haste_Input in m || .Projected in m) {
			continue
		}
		cells[i] = .Idle
		if !live || (!was_source && .Emitted not_in m) {continue}
		switch g {
		case ':', '%', '!', '?', '=':
		case ';':
			if i % w == w - 1 || grid.cells[i + 1] == orca.EMPTY_GLYPH {continue}
		case:
			continue
		}
		cells[i] = .Source
		append(&pending, i)
	}

	for len(pending) > 0 {
		i := pop(&pending)
		neighbors := [4]int{i - 1, i + 1, i - w, i + w}
		if i % w == 0 {neighbors[0] = -1}
		if i % w == w - 1 {neighbors[1] = -1}
		for j in neighbors {
			if j < 0 || j >= len(cells) || cells[j] != .Idle {continue}
			cells[j] = .Active
			append(&pending, j)
		}
	}
}

Program_Side :: enum {
	Top,
	Bottom,
	Left,
	Right,
}
Program_Edges :: bit_set[Program_Side;u8]

program_edges :: proc(cells: []Program_Cell, w, i: int) -> Program_Edges {
	edges: Program_Edges
	if i < w || cells[i - w] == .Empty {edges += {.Top}}
	if i + w >= len(cells) || cells[i + w] == .Empty {edges += {.Bottom}}
	if i % w == 0 || cells[i - 1] == .Empty {edges += {.Left}}
	if i % w == w - 1 || cells[i + 1] == .Empty {edges += {.Right}}
	return edges
}

draw_program_borders :: proc(cells: []Program_Cell, w: int, layout: Layout) {
	cw, ch := layout.cell_w, layout.cell_h
	if cw < 3 {return}
	t := clamp(cw * 0.09, 1, 2)
	for cell, i in cells {
		if cell == .Empty {continue}
		edges := program_edges(cells, w, i)
		if edges == {} {continue}
		color := PROGRAM_IDLE if cell == .Idle else PROGRAM_ACTIVE
		x := layout.origin_x + f32(i % w) * cw
		y := layout.origin_y + f32(i / w) * ch
		if .Top in edges {k2.draw_rect({x, y, cw, t}, color)}
		if .Bottom in edges {k2.draw_rect({x, y + ch - t, cw, t}, color)}
		if .Left in edges {k2.draw_rect({x, y, t, ch}, color)}
		if .Right in edges {k2.draw_rect({x + cw - t, y, t, ch}, color)}
	}
}
