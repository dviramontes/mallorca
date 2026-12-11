package main

import orca "core"
import "core:fmt"

// Describe input geometry, including empty inputs and untriggered lowercase
// operators. Keep offsets in sync with core/sim.odin; this never ticks the VM.
argument_description :: proc(grid: orca.Grid, ox, oy, cx, cy: int) -> string {
	g := orca.grid_get(grid, ox, oy)
	dx, dy := cx - ox, cy - oy
	if dx == 0 && dy == 0 {return ""}
	left := int(orca.index_of(orca.grid_get(grid, ox - 1, oy)))
	if dy != 0 {
		if dx == 0 {
			switch orca.glyph_lowered(g) {
			case 'j':
				if dy == -1 {return "value: copy the cell above"}
			case 'h':
				if dy == 1 {return "operand: prevent this cell from running"}
			case 'i', 'z':
				if dy == 1 {return "value: current value, updated in place"}
			}
		}
		return ""
	}
	switch g {
	case ':', '%':
		switch dx {
		case 1:
			return "channel: 0 = all; 1-15 = matching MIDI channel"
		case 2:
			return "octave: MIDI note base in groups of 12"
		case 3:
			return "note: C D E F G A B; lowercase = sharp"
		case 4:
			return "velocity: 1-g; . = full; 0 = silent"
		case 5:
			return "length: note duration in ticks"
		}
	case '!', '?':
		if dx == 1 {return "channel: 0 = all; 1-15 = matching MIDI channel"}
		if g == '!' {
			if dx == 2 {return "controller: MIDI CC number"}
			if dx == 3 {return "value: 0-z scaled to 0-127"}
		} else {
			if dx == 2 {return "coarse bend: most-significant 7 bits (0-z)"}
			if dx == 3 {return "fine bend: least-significant 7 bits (0-z)"}
		}
	case '=':
		if dx == 1 {return "path: OSC address glyph"}
		if dx == 2 {return "length: number of values to send"}
		count := min(int(orca.index_of(orca.grid_get(grid, ox + 2, oy))), orca.OSC_INT_COUNT)
		if dx >= 3 && dx < 3 + count {return "value: OSC integer payload"}
	case ';':
		if dx > 0 && dx <= orca.UDP_STRING_COUNT {
			for i in 1 ..< dx {
				if orca.grid_get(grid, ox + i, oy) == '.' {return ""}
			}
			return "message: UDP text; . ends the message"
		}
	}
	switch orca.glyph_lowered(g) {
	case 'a', 'b', 'f', 'l', 'm':
		if dx == -1 {return "a: first input value"}
		if dx == 1 {return "b: second input value"}
	case 'c', 'd':
		if dx == -1 {return "rate: ticks per step (default 1)"}
		if dx == 1 {return "mod: steps per cycle (default 8)"}
	case 'g':
		if dx == -3 {return "x: destination columns to the right (0 = same column)"}
		if dx == -2 {return "y: destination rows below (0 = next row)"}
		if dx == -1 {return "length: number of cells to copy from the right"}
		if dx > 0 && dx <= left {return fmt.tprintf("source %d: cell to copy", dx)}
	case 'i':
		if dx == -1 {return "step: amount added each tick (default 1)"}
		if dx == 1 {return "mod: wrap value (default 36)"}
	case 'k':
		if dx == -1 {return "length: number of variable names (default 1)"}
		if dx > 0 && dx <= max(left, 1) {return "variable: name to read"}
	case 'o', 'x':
		if dx == -2 {
			if orca.glyph_lowered(g) ==
			   'o' {return "x: source offset to the right (0 = next column)"}
			return "x: destination columns to the right"
		}
		if dx == -1 {
			if orca.glyph_lowered(g) == 'o' {return "y: source rows below (0 = same row)"}
			return "y: destination rows below (0 = next row)"
		}
		if orca.glyph_lowered(g) == 'x' && dx == 1 {return "value: cell to write at the offset"}
	case 'p', 't':
		if dx == -2 {return "key: zero-based position within the sequence"}
		if dx == -1 {return "length: number of sequence cells"}
		if orca.glyph_lowered(g) == 'p' &&
		   dx == 1 {return "value: cell to write into the sequence below"}
		if orca.glyph_lowered(g) == 't' &&
		   dx > 0 &&
		   dx <= left {return fmt.tprintf("step %d: sequence value", dx)}
	case 'q':
		if dx == -3 {return "x: source offset to the right (0 = next column)"}
		if dx == -2 {return "y: source rows below (0 = same row)"}
		if dx == -1 {return "length: number of cells to read"}
	case 'r':
		if dx == -1 {return "min: lower random bound (inclusive)"}
		if dx == 1 {return "max: upper random bound (exclusive; . = 36)"}
	case 'u':
		if dx == -1 {return "steps: number of hits per cycle (default 1)"}
		if dx == 1 {return "max: cycle length in ticks (default 8)"}
	case 'v':
		if dx == -1 {return "write: variable name; . switches to reading"}
		if dx == 1 {
			if orca.grid_get(grid, ox - 1, oy) == '.' {return "read: variable name to retrieve"}
			return "value: data to store in the named variable"
		}
	case 'y':
		if dx == -1 {return "value: copy the cell to the left"}
	case 'z':
		if dx == -1 {return "rate: maximum change per tick (default 1)"}
		if dx == 1 {return "target: value to approach"}
	}
	return ""
}

// Argument ownership takes priority over the glyph's operator name. In
// particular, a G source containing C is data, not a clock. Marks exclude
// locked data/comment cells as candidate owners. Scan order breaks ties.
hint_owner_hidden :: proc(glyph: u8, mark: orca.Mark) -> bool {
	if mark & {.Lock, .Sleep} == {} {return false}
	// Event operators mark themselves Output+Lock only when they fire. They
	// remain operators on those ticks; Input/Sleep still identifies data.
	if .Output in mark && mark & {.Input, .Sleep} == {} {
		switch glyph {
		case ':', '%', '!', '?', '=', ';':
			return false
		}
	}
	return true
}

cell_hint :: proc(
	grid: orca.Grid,
	marks: []orca.Mark,
	cx, cy: int,
) -> (
	text: string,
	is_argument: bool,
) {
	if cx < 0 || cy < 0 || cx >= grid.width || cy >= grid.height {return "", false}
	for oy in max(0, cy - 1) ..< min(grid.height, cy + 2) {
		for ox in 0 ..< grid.width {
			i := oy * grid.width + ox
			if i < len(marks) && hint_owner_hidden(grid.cells[i], marks[i]) {continue}
			name := operator_name(grid.cells[i])
			if name == "" {continue}
			description := argument_description(grid, ox, oy, cx, cy)
			if description != "" {return fmt.tprintf("%s: %s", name, description), true}
		}
	}
	i := cy * grid.width + cx
	if i < len(marks) && hint_owner_hidden(grid.cells[i], marks[i]) {return "", false}
	switch grid.cells[i] {
	case ':': return "midi (note): : channel octave note velocity length", false
	case '%': return "midi (mono): % channel octave note velocity length", false
	}
	return operator_name(grid.cells[i]), false
}
