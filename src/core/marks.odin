package core

Mark_Flag :: enum u8 {
	Input,
	Output,
	Haste_Input,
	Lock,
	Sleep,
	Projected,
	Emitted,
}

Mark :: bit_set[Mark_Flag;u8]

make_marks :: proc(grid: Grid, allocator := context.allocator) -> []Mark {
	return make([]Mark, grid.width * grid.height, allocator)
}

clear_marks :: proc(marks: []Mark) {
	for &m in marks {
		m = {}
	}
}
