package main

import "core:math"
import "core:testing"

@(test)
test_parse_osc :: proc(t: ^testing.T) {
	data := [?]u8 {
		'/',
		'c',
		0,
		0,
		',',
		'i',
		'i',
		'i',
		0,
		0,
		0,
		0,
		0,
		0,
		0,
		18,
		0,
		0,
		0,
		35,
		0,
		0,
		0,
		1,
	}
	message, ok := parse_osc(data[:])
	testing.expect(t, ok)
	testing.expect_value(t, message.path, 'c')
	testing.expect_value(t, message.values, [8]i32{18, 35, 1, 0, 0, 0, 0, 0})
	for size in 0 ..< len(data) {
		_, cut_ok := parse_osc(data[:size])
		testing.expect(t, !cut_ok)
	}
}

@(test)
test_shape_sources :: proc(t: ^testing.T) {
	load_shape_sources()
	defer for shape in shapes {
		delete(shape.source)
	}
	testing.expect_value(t, shapes[5].source, "exp(-1.1 * b)")
	for shape in shapes {
		testing.expect(t, shape.source != "" && len(shape.source) < 60, shape.name)
	}
}

@(test)
test_figure_sounds_then_fades :: proc(t: ^testing.T) {
	e := new(Engine)
	defer free(e)
	engine_init(e, 120, 1)
	inbox_push(&e.inbox, {'r', 5, {12, 1, 2, 4, 0, 0, 0, 0}, {}})
	inbox_push(&e.inbox, {'h', 1, {35, 0, 0, 0, 0, 0, 0, 0}, {}})
	loudest, last: f32
	out: [CHUNK][2]f32
	for _ in 0 ..< 600 {
		fill(e, out[:])
		last = 0
		for sample in out {
			testing.expect(t, !math.is_nan(sample.x) && !math.is_nan(sample.y))
			last = max(last, abs(sample.x), abs(sample.y))
		}
		loudest = max(loudest, last)
	}
	testing.expect(t, loudest > 0.2 && loudest <= 0.9)
	testing.expect(t, last < 0.001)
	testing.expect_value(t, latest(e).count, 600 * CHUNK)
}
