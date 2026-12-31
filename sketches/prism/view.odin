package main

import "core:fmt"
import "core:hash"
import "core:os"
import gl "vendor:OpenGL"

SCENE_SHADER_PATH :: "sketches/prism/shaders/scene.frag"
POST_SHADER_PATH :: "sketches/prism/shaders/post.frag"

EMBED_SCREEN_VERT :: #load("shaders/screen.vert", string)
EMBED_SCENE_FRAG :: #load("shaders/scene.frag", string)
EMBED_POST_FRAG :: #load("shaders/post.frag", string)
EMBED_HUD_VERT :: #load("shaders/hud.vert", string)
EMBED_HUD_FRAG :: #load("shaders/hud.frag", string)

HUD_MAX :: 128
NUM_PRISMS :: 9

Hud_Rect :: struct {
	rect: [4]f32,
	tint: [4]f32,
}

State :: struct {
	time:          f32,
	lamp:          f32,
	lamp_goal:     f32,
	lamp_vel:      f32,
	dim:           f32,
	dim_goal:      f32,
	dim_vel:       f32,
	aim:           [2]f32,
	aim_goal:      [2]f32,
	aim_drag:      [2]f32,
	aim_vel:       [2]f32,
	space:         f32,
	space_goal:    f32,
	space_vel:     f32,
	cam:              [3]f32,
	cam_goal:         [3]f32,
	cam_drag:         [3]f32,
	cam_vel:          [3]f32,
	cam_erratic:      f32,
	cam_erratic_goal: f32,
	cam_erratic_vel:  f32,
	erratic_timer:    f32,
	erratic_step:     u32,
	erratic_jump:     [3]f32,
	prism_rot:        [NUM_PRISMS]f32,
	motion_time:   f32,
	auto_motion:   bool,
	band:          [5]f32,
	ripple:        [5]f32,
	top_band:      [7]f32,
	top_ripple:    [7]f32,
	audio:         [4]f32,
	audio_goal:    [4]f32,
	step_x:        int,
	step_y:        int,
	step_band:     [16]int,
	step_glow:     [16]f32,
	top_step_x:    int,
	top_step_y:    int,
	top_step_band: [16]int,
	top_step_glow: [16]f32,
	show_hud:      bool,
}

View :: struct {
	empty_vao:    u32,
	fbo:          u32,
	color_tex:    u32,
	fb_w:         i32,
	fb_h:         i32,
	scene_prog:   u32,
	post_prog:    u32,
	hud_prog:     u32,
	hud_vao:      u32,
	hud_vbo:      u32,
	hud_rects:    [HUD_MAX]Hud_Rect,
	hud_count:    int,
	scene_hash:   u64,
	post_hash:    u64,
	reload_timer: f64,
}

BAND_RGB := [5][3]f32 {
	{1.00, 0.90, 0.56},
	{0.28, 0.78, 1.00},
	{0.16, 0.44, 0.98},
	{0.42, 0.24, 0.88},
	{0.88, 0.26, 0.62},
}

TOP_BAND_RGB := [7][3]f32 {
	{1.00, 0.54, 0.28},
	{1.00, 0.84, 0.22},
	{0.62, 0.94, 0.26},
	{0.18, 0.88, 0.56},
	{0.14, 0.72, 0.96},
	{0.96, 0.28, 0.42},
	{0.88, 0.46, 0.84},
}

compile_program :: proc(name, vertex, fragment: string) -> (program: u32, ok: bool) {
	program, ok = gl.load_shaders_source(vertex, fragment)
	if !ok {
		compile, _, link, _ := gl.get_last_error_messages()
		fmt.eprintfln("%s shader error: %s%s", name, compile, link)
		return 0, false
	}
	return program, true
}

read_shader_or_fallback :: proc(path, fallback: string) -> (src: string, digest: u64, owned: bool) {
	data, err := os.read_entire_file(path, context.allocator)
	if err == nil && len(data) > 0 {
		return string(data), hash.fnv64a(data), true
	}
	return fallback, hash.fnv64a(transmute([]u8)fallback), false
}

resize_target :: proc(v: ^View, w, h: i32) {
	if w <= 0 || h <= 0 || (w == v.fb_w && h == v.fb_h && v.fbo != 0) {
		return
	}
	if v.color_tex == 0 {
		gl.GenTextures(1, &v.color_tex)
	}
	if v.fbo == 0 {
		gl.GenFramebuffers(1, &v.fbo)
	}
	v.fb_w = w
	v.fb_h = h
	gl.BindTexture(gl.TEXTURE_2D, v.color_tex)
	gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, nil)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
	gl.TexParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
	gl.BindFramebuffer(gl.FRAMEBUFFER, v.fbo)
	gl.FramebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, v.color_tex, 0)
	gl.BindFramebuffer(gl.FRAMEBUFFER, 0)
}

view_init :: proc(v: ^View, w, h: i32) -> bool {
	gl.GenVertexArrays(1, &v.empty_vao)
	resize_target(v, w, h)

	scene_src, scene_h, scene_owned := read_shader_or_fallback(SCENE_SHADER_PATH, EMBED_SCENE_FRAG)
	defer if scene_owned { delete(scene_src) }
	post_src, post_h, post_owned := read_shader_or_fallback(POST_SHADER_PATH, EMBED_POST_FRAG)
	defer if post_owned { delete(post_src) }

	ok: bool
	v.scene_prog, ok = compile_program("scene", EMBED_SCREEN_VERT, scene_src)
	if !ok {
		return false
	}
	v.post_prog, ok = compile_program("post", EMBED_SCREEN_VERT, post_src)
	if !ok {
		return false
	}
	v.hud_prog, ok = compile_program("hud", EMBED_HUD_VERT, EMBED_HUD_FRAG)
	if !ok {
		return false
	}
	v.scene_hash = scene_h
	v.post_hash = post_h

	gl.GenVertexArrays(1, &v.hud_vao)
	gl.BindVertexArray(v.hud_vao)
	gl.GenBuffers(1, &v.hud_vbo)
	gl.BindBuffer(gl.ARRAY_BUFFER, v.hud_vbo)
	gl.BufferData(gl.ARRAY_BUFFER, size_of(v.hud_rects), nil, gl.DYNAMIC_DRAW)

	gl.EnableVertexAttribArray(0)
	gl.VertexAttribPointer(0, 4, gl.FLOAT, false, size_of(Hud_Rect), offset_of(Hud_Rect, rect))
	gl.VertexAttribDivisor(0, 1)

	gl.EnableVertexAttribArray(1)
	gl.VertexAttribPointer(1, 4, gl.FLOAT, false, size_of(Hud_Rect), offset_of(Hud_Rect, tint))
	gl.VertexAttribDivisor(1, 1)

	gl.BindVertexArray(0)
	return true
}

view_hot_reload :: proc(v: ^View, dt: f64) {
	v.reload_timer += dt
	if v.reload_timer < 0.35 {
		return
	}
	v.reload_timer = 0

	if data, err := os.read_entire_file(SCENE_SHADER_PATH, context.allocator); err == nil {
		defer delete(data)
		h := hash.fnv64a(data)
		if h != v.scene_hash {
			v.scene_hash = h
			if prog, ok := compile_program("scene", EMBED_SCREEN_VERT, string(data)); ok {
				gl.DeleteProgram(v.scene_prog)
				v.scene_prog = prog
				fmt.println("reloaded scene.frag")
			}
		}
	}
	if data, err := os.read_entire_file(POST_SHADER_PATH, context.allocator); err == nil {
		defer delete(data)
		h := hash.fnv64a(data)
		if h != v.post_hash {
			v.post_hash = h
			if prog, ok := compile_program("post", EMBED_SCREEN_VERT, string(data)); ok {
				gl.DeleteProgram(v.post_prog)
				v.post_prog = prog
				fmt.println("reloaded post.frag")
			}
		}
	}
}

hud_push :: proc(v: ^View, x, y, w, h: f32, tint: [4]f32) {
	if v.hud_count < HUD_MAX {
		v.hud_rects[v.hud_count] = {{x, y, w, h}, tint}
		v.hud_count += 1
	}
}

build_hud :: proc(v: ^View, s: ^State, w, h: f32) {
	v.hud_count = 0
	pad := f32(28)
	cell := f32(18)
	gap := f32(4)
	grid_size := cell * 4 + gap * 3
	x0 := pad
	y_bot := h - pad - grid_size
	y_top := y_bot - grid_size - 24

	hud_push(v, x0 - 10, y_top - 10, grid_size + 20, grid_size * 2 + 44, {0.06, 0.07, 0.09, 0.55})

	for row in 0 ..< 4 {
		for col in 0 ..< 4 {
			idx := row * 4 + col
			cx := x0 + f32(col) * (cell + gap)

			cy_top := y_top + f32(row) * (cell + gap)
			active_top := col == s.top_step_x && row == s.top_step_y
			glow_top := s.top_step_glow[idx]
			tc := TOP_BAND_RGB[clamp(s.top_step_band[idx], 0, 6)]
			base := [3]f32{0.20, 0.22, 0.25}
			mix_top := clamp(glow_top + (0.35 if active_top else 0.0), 0.0, 1.0)
			rgb_top := base * (1 - mix_top) + tc * mix_top
			hud_push(v, cx, cy_top, cell, cell, {rgb_top.r, rgb_top.g, rgb_top.b, 0.45 + 0.50 * mix_top})

			cy_bot := y_bot + f32(row) * (cell + gap)
			active_bot := col == s.step_x && row == s.step_y
			glow_bot := s.step_glow[idx]
			bc := BAND_RGB[clamp(s.step_band[idx], 0, 4)]
			mix_bot := clamp(glow_bot + (0.35 if active_bot else 0.0), 0.0, 1.0)
			rgb_bot := base * (1 - mix_bot) + bc * mix_bot
			hud_push(v, cx, cy_bot, cell, cell, {rgb_bot.r, rgb_bot.g, rgb_bot.b, 0.45 + 0.50 * mix_bot})
		}
	}

	bar_x := x0 + grid_size + 22
	bar_w := f32(9)
	bar_gap := f32(5)
	for i in 0 ..< 7 {
		tc := TOP_BAND_RGB[i]
		bh := max(4.0, grid_size * clamp(0.18 + s.top_band[i] * 0.82, 0.0, 1.0))
		bx := bar_x + f32(i) * (bar_w + bar_gap)
		hud_push(v, bx, y_top + grid_size - bh, bar_w, bh, {tc.r, tc.g, tc.b, 0.85})
	}
	for i in 0 ..< 5 {
		bc := BAND_RGB[i]
		bh := max(4.0, grid_size * clamp(0.18 + s.band[i] * 0.82, 0.0, 1.0))
		bx := bar_x + f32(i) * (bar_w + bar_gap)
		hud_push(v, bx, y_bot + grid_size - bh, bar_w, bh, {bc.r, bc.g, bc.b, 0.85})
	}
}

view_draw :: proc(v: ^View, s: ^State, w, h: i32) {
	view_draw_to(v, s, w, h, 0)
}

view_draw_to :: proc(v: ^View, s: ^State, w, h: i32, target_fbo: u32) {
	if w <= 0 || h <= 0 {
		return
	}
	resize_target(v, w, h)

	gl.Disable(gl.BLEND)
	gl.BindFramebuffer(gl.FRAMEBUFFER, v.fbo)
	gl.Viewport(0, 0, w, h)
	gl.UseProgram(v.scene_prog)

	gl.Uniform2f(gl.GetUniformLocation(v.scene_prog, "u_res"), f32(w), f32(h))
	gl.Uniform1f(gl.GetUniformLocation(v.scene_prog, "u_time"), s.time)
	gl.Uniform1f(gl.GetUniformLocation(v.scene_prog, "u_lamp"), s.lamp * s.dim)
	gl.Uniform2f(gl.GetUniformLocation(v.scene_prog, "u_aim"), s.aim.x, s.aim.y)
	gl.Uniform1f(gl.GetUniformLocation(v.scene_prog, "u_space"), s.space)
	gl.Uniform3f(gl.GetUniformLocation(v.scene_prog, "u_cam"), s.cam.x, s.cam.y, max(s.cam.z, 0.08))
	gl.Uniform1fv(gl.GetUniformLocation(v.scene_prog, "u_prism_rot"), NUM_PRISMS, &s.prism_rot[0])
	gl.Uniform1fv(gl.GetUniformLocation(v.scene_prog, "u_band"), 5, &s.band[0])
	gl.Uniform1fv(gl.GetUniformLocation(v.scene_prog, "u_ripple"), 5, &s.ripple[0])
	gl.Uniform1fv(gl.GetUniformLocation(v.scene_prog, "u_top_band"), 7, &s.top_band[0])
	gl.Uniform1fv(gl.GetUniformLocation(v.scene_prog, "u_top_ripple"), 7, &s.top_ripple[0])
	gl.Uniform4f(
		gl.GetUniformLocation(v.scene_prog, "u_audio"),
		s.audio[0],
		s.audio[1],
		s.audio[2],
		s.audio[3],
	)

	gl.BindVertexArray(v.empty_vao)
	gl.DrawArrays(gl.TRIANGLES, 0, 3)

	gl.BindFramebuffer(gl.FRAMEBUFFER, target_fbo)
	gl.Viewport(0, 0, w, h)
	gl.UseProgram(v.post_prog)
	gl.ActiveTexture(gl.TEXTURE0)
	gl.BindTexture(gl.TEXTURE_2D, v.color_tex)
	gl.Uniform1i(gl.GetUniformLocation(v.post_prog, "u_scene"), 0)
	gl.Uniform2f(gl.GetUniformLocation(v.post_prog, "u_res"), f32(w), f32(h))
	gl.Uniform1f(gl.GetUniformLocation(v.post_prog, "u_time"), s.time)
	gl.Uniform1f(gl.GetUniformLocation(v.post_prog, "u_space"), s.space)
	gl.DrawArrays(gl.TRIANGLES, 0, 3)

	if s.show_hud {
		build_hud(v, s, f32(w), f32(h))
		gl.Enable(gl.BLEND)
		gl.BlendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
		gl.UseProgram(v.hud_prog)
		gl.Uniform2f(gl.GetUniformLocation(v.hud_prog, "u_res"), f32(w), f32(h))
		gl.BindVertexArray(v.hud_vao)
		gl.BindBuffer(gl.ARRAY_BUFFER, v.hud_vbo)
		gl.BufferSubData(gl.ARRAY_BUFFER, 0, v.hud_count * size_of(Hud_Rect), &v.hud_rects)
		gl.DrawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, i32(v.hud_count))
	}
}
