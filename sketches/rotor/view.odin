package main

import "core:fmt"
import "core:math"
import "core:os"
import gl "vendor:OpenGL"
import tt "vendor:stb/truetype"

CELLS :: 6000
FONT :: "/System/Library/Fonts/Menlo.ttc"
FONT_SIZE :: 50
CELL_H :: 62
GLYPHS :: 95
LINE_POINTS :: 40000

DARK :: [3]f32{7, 7, 12}
LIGHT :: [3]f32{232, 230, 224}
NEW :: [3]f32{255, 112, 72}
OLD :: [3]f32{86, 150, 235}

Cell :: struct {
	rect:  [4]f32,
	tint:  [4]f32,
	glyph: f32,
}

Target :: struct {
	frame:   u32,
	texture: u32,
}

View :: struct {
	points:      int,
	empty:       u32,
	samples:     u32,
	fresh:       Target,
	kept:        Target,
	dots:        u32,
	blend:       u32,
	tone:        u32,
	cells:       u32,
	cells_array: u32,
	buffer:      u32,
	font:        u32,
	cell_w:      f32,
	seen_figure: int,
	frame:       int,
	layout:      [CELLS]Cell,
	used:        int,
}

make_program :: proc(name, vertex, fragment: string) -> u32 {
	program, ok := gl.load_shaders_source(vertex, fragment)
	if !ok {
		compile, _, link, _ := gl.get_last_error_messages()
		fmt.eprintfln("%s shader: %s%s", name, compile, link)
		os.exit(1)
	}
	return program
}

make_texture :: proc(
	internal: i32,
	w, h: i32,
	format, type: u32,
	filter: i32,
	data: rawptr = nil,
) -> (
	texture: u32,
) {
	gl.GenTextures(1, &texture)
	gl.BindTexture(gl.TEXTURE_2D, texture)
	gl.TexImage2D(gl.TEXTURE_2D, 0, internal, w, h, 0, format, type, data)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
	return
}

make_target :: proc() -> (target: Target) {
	target.texture = make_texture(gl.RG16F, W, H, gl.RG, gl.HALF_FLOAT, gl.LINEAR)
	gl.GenFramebuffers(1, &target.frame)
	gl.BindFramebuffer(gl.FRAMEBUFFER, target.frame)
	gl.FramebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, target.texture, 0)
	gl.ClearColor(0, 0, 0, 0)
	gl.Clear(gl.COLOR_BUFFER_BIT)
	return
}

uniform :: proc(program: u32, name: cstring, value: $T) {
	at := gl.GetUniformLocation(program, name)
	when T == f32 {
		gl.Uniform1f(at, value)
	} else when T == i32 {
		gl.Uniform1i(at, value)
	} else when T == [3]f32 {
		gl.Uniform3f(at, value.x, value.y, value.z)
	} else {
		#panic("unsupported uniform type")
	}
}

view_init :: proc(v: ^View, points: int) {
	v.points = points
	v.seen_figure = -1
	gl.Enable(gl.BLEND)
	gl.Enable(gl.PROGRAM_POINT_SIZE)
	gl.PixelStorei(gl.UNPACK_ALIGNMENT, 1)
	gl.GenVertexArrays(1, &v.empty)
	v.samples = make_texture(gl.RG32F, 256, 256, gl.RG, gl.FLOAT, gl.NEAREST)
	v.fresh, v.kept = make_target(), make_target()

	screen := #load("shaders/screen.vert", string)
	v.dots = make_program(
		"points",
		#load("shaders/points.vert", string),
		#load("shaders/points.frag", string),
	)
	v.blend = make_program("blend", screen, #load("shaders/blend.frag", string))
	v.tone = make_program("tone", screen, #load("shaders/tone.frag", string))
	v.cells = make_program(
		"cells",
		#load("shaders/cells.vert", string),
		#load("shaders/cells.frag", string),
	)
	gl.UseProgram(v.tone)
	uniform(v.tone, "dark", DARK / 255)
	uniform(v.tone, "light", LIGHT / 255)
	uniform(v.tone, "newer", NEW / 255)
	uniform(v.tone, "older", OLD / 255)

	gl.GenVertexArrays(1, &v.cells_array)
	gl.BindVertexArray(v.cells_array)
	gl.GenBuffers(1, &v.buffer)
	gl.BindBuffer(gl.ARRAY_BUFFER, v.buffer)
	gl.BufferData(gl.ARRAY_BUFFER, size_of(v.layout), nil, gl.DYNAMIC_DRAW)
	attribute :: proc(program: u32, name: cstring, size: i32, offset: uintptr) {
		at := u32(gl.GetAttribLocation(program, name))
		gl.EnableVertexAttribArray(at)
		gl.VertexAttribPointer(at, size, gl.FLOAT, false, size_of(Cell), offset)
		gl.VertexAttribDivisor(at, 1)
	}
	attribute(v.cells, "rect", 4, offset_of(Cell, rect))
	attribute(v.cells, "tint", 4, offset_of(Cell, tint))
	attribute(v.cells, "glyph", 1, offset_of(Cell, glyph))
	make_font(v)
}

make_font :: proc(v: ^View) {
	data, err := os.read_entire_file(FONT, context.allocator)
	if err != nil {
		fmt.eprintfln("cannot read %s", FONT)
		os.exit(1)
	}
	defer delete(data)
	info: tt.fontinfo
	if !tt.InitFont(&info, raw_data(data), tt.GetFontOffsetForIndex(raw_data(data), 0)) {
		fmt.eprintfln("cannot use %s", FONT)
		os.exit(1)
	}
	scale := tt.ScaleForMappingEmToPixels(&info, FONT_SIZE)
	advance, ascent: i32
	tt.GetCodepointHMetrics(&info, '0', &advance, nil)
	tt.GetFontVMetrics(&info, &ascent, nil, nil)
	cell := i32(math.round(f32(advance) * scale))
	base := i32(math.ceil(f32(ascent) * scale))
	width := cell * GLYPHS
	pixels := make([]u8, width * CELL_H)
	defer delete(pixels)
	for i in 0 ..< i32(GLYPHS) {
		x0, y0, x1, y1: i32
		letter := rune(32 + i)
		tt.GetCodepointBitmapBox(&info, letter, scale, scale, &x0, &y0, &x1, &y1)
		x := i * cell + max(x0, 0)
		y := max(base + y0, 0)
		w := min(x1 - x0, width - x)
		h := min(y1 - y0, CELL_H - y)
		if w > 0 && h > 0 {
			tt.MakeCodepointBitmap(
				&info,
				raw_data(pixels[y * width + x:]),
				w,
				h,
				width,
				scale,
				scale,
				letter,
			)
		}
	}
	v.cell_w = f32(cell)
	v.font = make_texture(
		gl.R8,
		width,
		CELL_H,
		gl.RED,
		gl.UNSIGNED_BYTE,
		gl.LINEAR,
		raw_data(pixels),
	)
	gl.GenerateMipmap(gl.TEXTURE_2D)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
}

draw :: proc(
	v: ^View,
	s: ^Snapshot,
	ring: ^[RING][2]f32,
	now: int,
	target: u32,
	viewport: [4]i32,
) {
	figure := &s.figure
	have := min(s.beat, f64(max(figure.age - (s.count - 1 - now), 2)))
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, v.samples)
	gl.TexSubImage2D(gl.TEXTURE_2D, 0, 0, 0, 256, 256, gl.RG, gl.FLOAT, ring)

	v.frame += 1
	gl.BindFramebuffer(gl.FRAMEBUFFER, v.fresh.frame)
	gl.Viewport(0, 0, W, H)
	gl.ClearColor(0, 0, 0, 0)
	gl.Clear(gl.COLOR_BUFFER_BIT)
	gl.BlendFunc(gl.ONE, gl.ONE)
	gl.BindVertexArray(v.empty)
	gl.UseProgram(v.dots)
	uniform(v.dots, "now", i32(now %% RING))
	uniform(v.dots, "seed", i32(v.frame * 7919 % 1_000_003 * 1009))
	uniform(v.dots, "have", f32(have))
	uniform(v.dots, "beat", f32(s.beat))
	uniform(v.dots, "period", f32(SR / figure.root))
	uniform(v.dots, "turn", f32(s.turn))
	uniform(v.dots, "zoom", f32(s.zoom))
	uniform(v.dots, "line", f32(0))
	uniform(
		v.dots,
		"light",
		f32(0.2 * 1_400_000 / f64(v.points) * math.pow(max(s.size / 0.6, 0.8), 1.6)),
	)
	gl.DrawArrays(gl.POINTS, 0, i32(v.points))
	uniform(v.dots, "line", f32(LINE_POINTS))
	uniform(v.dots, "light", f32(0.08))
	gl.DrawArrays(gl.POINTS, 0, LINE_POINTS)

	gl.BindFramebuffer(gl.FRAMEBUFFER, v.kept.frame)
	gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
	gl.UseProgram(v.blend)
	gl.BindTexture(gl.TEXTURE_2D, v.fresh.texture)
	uniform(v.blend, "share", f32(0.45) if figure.id == v.seen_figure else f32(1))
	v.seen_figure = figure.id
	gl.DrawArrays(gl.TRIANGLES, 0, 3)

	gl.BindFramebuffer(gl.FRAMEBUFFER, target)
	gl.Viewport(viewport.x, viewport.y, viewport.z, viewport.w)
	gl.UseProgram(v.tone)
	gl.BindTexture(gl.TEXTURE_2D, v.kept.texture)
	uniform(v.tone, "ink", i32(s.ink))
	gl.DrawArrays(gl.TRIANGLES, 0, 3)

	lay_out(v, s)
	gl.UseProgram(v.cells)
	gl.BindTexture(gl.TEXTURE_2D, v.font)
	gl.BindVertexArray(v.cells_array)
	gl.BindBuffer(gl.ARRAY_BUFFER, v.buffer)
	gl.BufferSubData(gl.ARRAY_BUFFER, 0, v.used * size_of(Cell), &v.layout)
	gl.DrawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, i32(v.used))
}

put :: proc(v: ^View, x, y, w, h: f32, color: [3]f32, glyph: f32 = -1) {
	if v.used < CELLS {
		c := color / 255
		v.layout[v.used] = {{x, y, w, h}, {c.r, c.g, c.b, 1}, glyph}
		v.used += 1
	}
}

text :: proc(v: ^View, x, y: f32, s: string, color: [3]f32, size: f32 = 25) -> f32 {
	w, h := v.cell_w * size / FONT_SIZE, f32(CELL_H) * size / FONT_SIZE
	for i in 0 ..< len(s) {
		if s[i] > ' ' && s[i] <= '~' {
			put(v, x + f32(i) * w, y, w, h, color, f32(s[i] - 32))
		}
	}
	return f32(len(s)) * w
}

lay_out :: proc(v: ^View, s: ^Snapshot) {
	v.used = 0
	fg, dim, hot := [3]f32{236, 236, 232}, [3]f32{104, 106, 116}, [3]f32{255, 112, 72}
	if s.ink {
		fg, dim, hot = {20, 20, 26}, {128, 126, 122}, {196, 62, 28}
	}
	shape := shapes[s.figure.shape]
	recent: [Sound]bool
	value: [Sound]f64
	for r, kind in s.recent {
		if s.count - r.at < SR * 12 / 100 {
			recent[kind], value[kind] = true, r.value
		}
	}

	if s.size > 0.03 {
		x0, y0, x1, y1 := f32(s.box.x0), f32(s.box.y0), f32(s.box.x1), min(f32(s.box.y1), 1150)
		put(v, x0, y0, x1 - x0, 1, dim)
		put(v, x0, y1, x1 - x0, 1, dim)
		put(v, x0, y0, 1, y1 - y0, dim)
		put(v, x1, y0, 1, y1 - y0, dim)
		label := fmt.tprintf("%s %.2f", shape.name, s.same)
		text(v, max(x0, 8), max(y0 - 26, 40), label, hot if recent[.Jolt] else fg, 19)
	}

	chord := ""
	levels := LEVELS
	for k, i in s.figure.k {
		if k != 0 {
			chord = fmt.tprintf(
				"%s%s%v*e(%d)",
				chord,
				" + " if chord != "" else "",
				levels[i],
				int(k),
			)
		}
	}
	Row :: struct {
		left, right: string,
		kind:        Sound,
	}
	rows := [?]Row {
		{
			fmt.tprintf("z = %s", chord if chord != "" else "0"),
			fmt.tprintf("hit(%.0f)", value[.Hit]),
			.Hit,
		},
		{fmt.tprintf("z *= %s", shape.source), "", nil},
		{fmt.tprintf("spin = %.1f, %.1f, %.1f", s.spin[0], s.spin[1], s.spin[2]), "tick()", .Tick},
		{fmt.tprintf("turn = %.1f", s.turn), "click()", .Click},
		{fmt.tprintf("size = %.2f", s.size), fmt.tprintf("tone(%.0f)", value[.Tone]), .Tone},
		{fmt.tprintf("same = %.2f", s.same), "jolt() -> spin", .Jolt},
	}
	for row, i in rows {
		y := f32(1180 + i * 40)
		end := 60 + text(v, 60, y, row.left, fg)
		if row.right == "" {
			continue
		}
		if recent[row.kind] {
			put(v, 692, y - 3, f32(len(row.right)) * v.cell_w / 2 + 16, 36, hot)
			put(v, end + 14, y + 14, 692 - end - 14, 2, hot)
		}
		text(v, 700, y, row.right, {255, 255, 255} if recent[row.kind] else dim)
	}

	for i in 0 ..< HISTORY {
		l := s.history[(s.looks + i) % HISTORY]
		x := 60 + f32(i) * 880 / HISTORY
		put(v, x, 1483 - l.peak.x * 38, 2, (l.peak.x + l.peak.y) * 38 + 2, fg)
		for kind in l.fired {
			put(v, x, 1536 + f32(kind) * 9, 2, 5, hot if kind == .Hit || kind == .Jolt else fg)
		}
	}
}
