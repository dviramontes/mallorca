package main

import "core:math"
import "core:strings"

Shape :: struct {
	name:   string,
	level:  proc(b: f64) -> f64,
	source: string,
}

hold :: proc(b: f64) -> f64 {return 1}
swell :: proc(b: f64) -> f64 {return 0.12 + 0.88 * math.pow(math.sin(math.PI * b / 2), 2)}
waist :: proc(b: f64) -> f64 {return math.sqrt(0.02 + 3.9 * math.pow(fract(b) - 0.5, 2))}
beads :: proc(b: f64) -> f64 {return 0.08 + 0.92 * math.pow(abs(math.sin(math.PI * 4 * b)), 0.7)}
gate :: proc(b: f64) -> f64 {return 1 if fract(b * 4) < 0.62 else 0.06}
decay :: proc(b: f64) -> f64 {return math.exp(-1.1 * b)}
silence :: proc(b: f64) -> f64 {return 0}

SILENCE :: 6

shapes := [?]Shape {
	{name = "hold", level = hold},
	{name = "swell", level = swell},
	{name = "waist", level = waist},
	{name = "beads", level = beads},
	{name = "gate", level = gate},
	{name = "decay", level = decay},
	{name = "silence", level = silence},
}

fract :: proc(x: f64) -> f64 {
	return x - math.floor(x)
}

load_shape_sources :: proc() {
	code := #load("shapes.odin", string)
	for &shape in shapes {
		head := strings.concatenate({"\n", shape.name, " :: proc"}, context.temp_allocator)
		at := strings.index(code, head)
		if at < 0 {
			continue
		}
		body := code[at + 1:]
		start := strings.index(body, "return ")
		if start < 0 {
			continue
		}
		body = body[start + len("return "):]
		end := strings.index_any(body, "}\n")
		if end < 0 {
			continue
		}
		source, _ := strings.replace_all(
			strings.trim_space(body[:end]),
			"math.",
			"",
			context.temp_allocator,
		)
		shape.source = strings.clone(source)
	}
}
