package main

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:math"
import "core:net"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:thread"
import "core:time"
import gl "vendor:OpenGL"
import "vendor:glfw"
import stbi "vendor:stb/image"

WIN_W :: 760
WIN_H :: 950

USAGE :: `prism: architectural light scene driven by Mallorca and SuperCollider.

    just sketch prism      evaluate prism.scd in SuperCollider, then press Space in Mallorca

Messages (0 to z):

    =s4 x y band note      lower prism 4x4 step (x 0-3, y 0-3, band 0-4, note 0=rest)
    =t4 x y band note      upper prism 4x4 step (x 0-3, y 0-3, band 0-6, note 0=rest)
    =l4 lamp aimX aimY space
                           main light brightness, 180-deg side sweep, height, bloom/reverb
    =d1 dim                main light master dimmer (0=off, z=full)
    =c4 yaw pitch zoom erratic
                           180-deg camera (i=center, pitch 0=underneath, erratic 0=smooth..z=chaotic)

Controls:
    Drag         orbit camera (180 deg left/right and all the way underneath)
    Shift+Drag   sweep light source (180 deg left/right and above/below)
    Scroll       zoom
    1-5          pulse lower prism bands 0-4
    Shift+1-7    pulse upper prism bands 0-6
    M            toggle auto rotation
    H            toggle 4x4 step HUD
    R            reset camera and spotlight
    Escape       quit

Options:
    --port=57130 --sc-port=57120 --render=PATH`

Options :: struct {
	port:    int,
	sc_port: int,
	render:  string,
	dim:     f32,
	has_dim: bool,
	aim:     [2]f32,
	cam:     [3]f32,
	has_cam: bool,
	rot:     [NUM_PRISMS]f32,
}

parse_options :: proc(args: []string) -> (o: Options, ok: bool) {
	o = {port = 57130, sc_port = 57120, dim = 1.0, cam = {0, 0, 1}}
	for arg in args {
		name, _, value := strings.partition(arg, "=")
		good: bool
		switch name {
		case "--port":
			o.port, good = strconv.parse_int(value)
			good &&= o.port > 0 && o.port < 65536
		case "--sc-port":
			o.sc_port, good = strconv.parse_int(value)
			good &&= o.sc_port >= 0 && o.sc_port < 65536
		case "--render":
			o.render, good = value, value != ""
		case "--dim":
			v, pok := strconv.parse_f32(value)
			o.dim, o.has_dim, good = clamp(v, 0, 1), true, pok
		case "--aim":
			xs, _, ys := strings.partition(value, ",")
			x, ok1 := strconv.parse_f32(xs)
			y, ok2 := strconv.parse_f32(ys)
			o.aim, good = {clamp(x, -1, 1), clamp(y, -1, 1)}, ok1 && ok2
		case "--cam":
			p1, _, rest := strings.partition(value, ",")
			p2, _, p3 := strings.partition(rest, ",")
			yaw, ok1 := strconv.parse_f32(p1)
			pitch, ok2 := strconv.parse_f32(p2)
			zoom, ok3 := strconv.parse_f32(p3)
			o.cam, o.has_cam, good = {yaw, pitch, zoom}, true, ok1 && ok2 && ok3
		case "--rot":
			parts := strings.split(value, ",", context.temp_allocator)
			good = len(parts) >= 1 && len(parts) <= NUM_PRISMS
			if good {
				vals: [NUM_PRISMS]f32
				for part, i in parts {
					r, pok := strconv.parse_f32(part)
					if !pok {
						good = false
						break
					}
					vals[i] = r
				}
				if good {
					for i in 0 ..< NUM_PRISMS {
						o.rot[i] = vals[i % len(parts)]
					}
				}
			}
		}
		if !good {
			fmt.eprintfln("cannot use %s", arg)
			return o, false
		}
	}
	return o, true
}

ease_in_out_quad :: proc(t: f32) -> f32 {
	x := clamp(t, 0.0, 1.0)
	if x < 0.5 {
		return 2.0 * x * x
	}
	u := -2.0 * x + 2.0
	return 1.0 - (u * u) * 0.5
}

ease_ping_pong :: proc(phase: f32) -> f32 {
	c := math.mod(phase, 1.0)
	if c < 0.0 {
		c += 1.0
	}
	if c < 0.5 {
		return ease_in_out_quad(c * 2.0) * 2.0 - 1.0
	}
	return (1.0 - ease_in_out_quad((c - 0.5) * 2.0)) * 2.0 - 1.0
}

smooth_damp :: proc(x, v: ^f32, target, smooth_time, dt: f32) {
	omega := 2.0 / max(smooth_time, 0.001)
	k := omega * dt
	decay := 1.0 / (1.0 + k + 0.48 * k * k + 0.235 * k * k * k)
	change := x^ - target
	temp := (v^ + omega * change) * dt
	v^ = (v^ - omega * temp) * decay
	x^ = target + (change + temp) * decay
}

state_init :: proc(s: ^State) {
	s.lamp = 1.0
	s.lamp_goal = 1.0
	s.dim = 1.0
	s.dim_goal = 1.0
	s.space = 0.32
	s.space_goal = 0.32
	s.cam = {0, 0, 1}
	s.cam_goal = {0, 0, 1}
	s.auto_motion = true
}

pulse_band :: proc(s: ^State, band: int, strength: f32) {
	b := clamp(band, 0, 4)
	s.band[b] = min(1.35, max(s.band[b], strength))
	s.ripple[b] = 0
}

pulse_top_band :: proc(s: ^State, band: int, strength: f32) {
	b := clamp(band, 0, 6)
	s.top_band[b] = min(1.45, max(s.top_band[b], strength))
	s.top_ripple[b] = 0
}

apply_message :: proc(s: ^State, msg: Message) {
	switch msg.path {
	case 's':
		x := int(msg.ints[0]) % 4
		y := int(msg.ints[1]) % 4
		band := int(msg.ints[2]) % 5
		note := msg.ints[3]
		s.step_x = x
		s.step_y = y
		idx := y * 4 + x
		s.step_band[idx] = band
		if note > 0 {
			strength := f32(0.55 + 0.45 * min(f32(note) / 24.0, 1.0))
			pulse_band(s, band, strength)
			s.step_glow[idx] = 1.0
		} else {
			s.step_glow[idx] = max(s.step_glow[idx], 0.25)
		}
	case 't':
		x := int(msg.ints[0]) % 4
		y := int(msg.ints[1]) % 4
		band := int(msg.ints[2]) % 7
		note := msg.ints[3]
		s.top_step_x = x
		s.top_step_y = y
		idx := y * 4 + x
		s.top_step_band[idx] = band
		if note > 0 {
			strength := f32(0.60 + 0.45 * min(f32(note) / 24.0, 1.0))
			pulse_top_band(s, band, strength)
			s.top_step_glow[idx] = 1.0
		} else {
			s.top_step_glow[idx] = max(s.top_step_glow[idx], 0.25)
		}
	case 'l':
		s.lamp_goal = f32(msg.ints[0]) / 35.0
		s.aim_goal.x = clamp((f32(msg.ints[1]) - 18.0) / 17.0, -1.0, 1.0)
		s.aim_goal.y = clamp((f32(msg.ints[2]) - 18.0) / 17.0, -1.0, 1.0)
		s.space_goal = f32(msg.ints[3]) / 35.0
	case 'd':
		s.dim_goal = f32(msg.ints[0]) / 35.0
	case 'c':
		s.cam_goal.x = clamp((f32(msg.ints[0]) - 18.0) / 17.0, -1.0, 1.0) * 1.50
		s.cam_goal.y = clamp((f32(msg.ints[1]) - 18.0) / 17.0, -1.0, 1.0) * 1.12
		z_in := f32(msg.ints[2])
		if z_in <= 18.0 {
			s.cam_goal.z = 0.10 + (z_in / 18.0) * 0.90
		} else {
			t := (z_in - 18.0) / 17.0
			s.cam_goal.z = 1.0 + t * t * 4.5
		}
		if msg.count >= 4 {
			s.cam_erratic_goal = f32(msg.ints[3]) / 35.0
		}
	case 'a':
		for i in 0 ..< min(msg.count, 4) {
			s.audio_goal[i] = clamp(msg.floats[i], 0.0, 2.0)
		}
	}
}

hash_f32 :: proc(n: u32) -> f32 {
	x := n
	x = (x ~ 61) ~ (x >> 16)
	x += x << 3
	x ~= x >> 4
	x *= 0x27d4eb2d
	x ~= x >> 15
	return f32(x & 0x00ffffff) / f32(0x01000000) * 2.0 - 1.0
}

state_update :: proc(s: ^State, dt: f32) {
	s.time += dt
	audio_ease := 1.0 - math.exp(-dt * 18.0)

	smooth_damp(&s.lamp, &s.lamp_vel, s.lamp_goal, 0.32, dt)
	smooth_damp(&s.dim, &s.dim_vel, s.dim_goal, 0.38, dt)
	smooth_damp(&s.space, &s.space_vel, s.space_goal, 0.45, dt)
	smooth_damp(&s.cam_erratic, &s.cam_erratic_vel, s.cam_erratic_goal, 0.35, dt)

	aim_target := [2]f32 {
		clamp(s.aim_goal.x + s.aim_drag.x, -1.0, 1.0),
		clamp(s.aim_goal.y + s.aim_drag.y, -1.0, 1.0),
	}
	smooth_damp(&s.aim.x, &s.aim_vel.x, aim_target.x, 0.55, dt)
	smooth_damp(&s.aim.y, &s.aim_vel.y, aim_target.y, 0.55, dt)

	periods := [NUM_PRISMS]f32{14, 18, 22, 26, 31, 36, 42, 48, 56}
	cam_auto := [3]f32{}
	if s.auto_motion {
		s.motion_time += dt
		for i in 0 ..< NUM_PRISMS {
			dir := f32(1.0) if i % 2 == 0 else f32(-1.0)
			phase := math.mod_f32(s.motion_time / periods[i], 1.0)
			s.prism_rot[i] = dir * ease_in_out_quad(phase) * math.TAU
		}
		cam_auto.x = -ease_ping_pong(s.motion_time / 40.0 + 0.25) * 1.15
		cam_auto.y = ease_ping_pong(s.motion_time / 54.0 + 0.25) * 0.26
	}

	err := clamp(s.cam_erratic, 0.0, 1.0)
	if err > 0.004 {
		s.erratic_timer -= dt
		if s.erratic_timer <= 0.0 {
			s.erratic_step += 1
			base_iv := 0.85 - err * 0.72
			jitter := 0.5 + 0.5 * abs(hash_f32(s.erratic_step * 97 + 13))
			s.erratic_timer = max(base_iv * jitter, 0.08)
			amp := err * err
			s.erratic_jump = {
				hash_f32(s.erratic_step * 31 + 1) * amp * 1.25,
				hash_f32(s.erratic_step * 53 + 7) * amp * 0.90,
				hash_f32(s.erratic_step * 71 + 19) * amp * 1.10,
			}
		}
		t := s.time
		wander := [3]f32 {
			(math.sin(t * 2.3) * 0.5 + math.sin(t * 5.7) * 0.35 + math.cos(t * 9.1) * 0.15) * err * 0.45,
			(math.cos(t * 1.9) * 0.5 + math.sin(t * 4.9) * 0.35 + math.sin(t * 8.3) * 0.15) * err * 0.35,
			(math.sin(t * 1.7) * 0.6 + math.cos(t * 4.3) * 0.4) * err * 0.40,
		}
		cam_auto += s.erratic_jump + wander
	} else {
		s.erratic_jump = {}
	}

	cam_target := [3]f32 {
		s.cam_goal.x + s.cam_drag.x + cam_auto.x,
		s.cam_goal.y + s.cam_drag.y + cam_auto.y,
		clamp(s.cam_goal.z + s.cam_drag.z + cam_auto.z, 0.08, 6.00),
	}
	cam_smooth := 0.85 * (1.0 - err * 0.88) + 0.05
	zoom_smooth := 0.55 * (1.0 - err * 0.82) + 0.05
	smooth_damp(&s.cam.x, &s.cam_vel.x, cam_target.x, cam_smooth, dt)
	smooth_damp(&s.cam.y, &s.cam_vel.y, cam_target.y, cam_smooth, dt)
	smooth_damp(&s.cam.z, &s.cam_vel.z, cam_target.z, zoom_smooth, dt)

	for i in 0 ..< 4 {
		s.audio[i] += (s.audio_goal[i] - s.audio[i]) * audio_ease
		s.audio_goal[i] *= math.exp(-dt * 4.5)
	}

	band_decay := math.exp(-dt * (2.6 - s.space * 1.1))
	for i in 0 ..< 5 {
		s.band[i] *= band_decay
		s.ripple[i] += dt
	}

	top_band_decay := math.exp(-dt * (0.85 - s.space * 0.35))
	for i in 0 ..< 7 {
		s.top_band[i] *= top_band_decay
		s.top_ripple[i] += dt
	}

	cell_decay := math.exp(-dt * 3.8)
	top_cell_decay := math.exp(-dt * 1.6)
	for i in 0 ..< 16 {
		s.step_glow[i] *= cell_decay
		s.top_step_glow[i] *= top_cell_decay
	}
}

scroll_callback :: proc "c" (window: glfw.WindowHandle, xoff, yoff: f64) {
	context = runtime.default_context()
	s := (^State)(glfw.GetWindowUserPointer(window))
	if s != nil {
		cur := max(s.cam_goal.z + s.cam_drag.z, 0.08)
		step := f32(yoff) * (0.04 + cur * 0.09)
		s.cam_drag.z = clamp(s.cam_drag.z + step, -0.92, 5.00)
	}
}

key_callback :: proc "c" (window: glfw.WindowHandle, key, scancode, action, mods: i32) {
	context = runtime.default_context()
	if action != glfw.PRESS {
		return
	}
	s := (^State)(glfw.GetWindowUserPointer(window))
	switch key {
	case glfw.KEY_ESCAPE:
		glfw.SetWindowShouldClose(window, true)
	case glfw.KEY_H:
		if s != nil {
			s.show_hud = !s.show_hud
		}
	case glfw.KEY_M:
		if s != nil {
			s.auto_motion = !s.auto_motion
		}
	case glfw.KEY_R:
		if s != nil {
			s.cam_drag = {}
			s.aim_drag = {}
		}
	case glfw.KEY_1 ..= glfw.KEY_7:
		if s != nil {
			idx := int(key - glfw.KEY_1)
			if (mods & glfw.MOD_SHIFT) != 0 {
				pulse_top_band(s, idx, 1.0)
			} else if idx < 5 {
				pulse_band(s, idx, 1.0)
			}
		}
	}
}

open_window :: proc(visible: bool) -> glfw.WindowHandle {
	if !glfw.Init() {
		return nil
	}
	glfw.WindowHint(glfw.VISIBLE, b32(visible))
	glfw.WindowHint(glfw.CONTEXT_VERSION_MAJOR, 4)
	glfw.WindowHint(glfw.CONTEXT_VERSION_MINOR, 1)
	glfw.WindowHint(glfw.OPENGL_PROFILE, glfw.OPENGL_CORE_PROFILE)
	glfw.WindowHint(glfw.OPENGL_FORWARD_COMPAT, b32(true))
	window := glfw.CreateWindow(WIN_W, WIN_H, "prism", nil, nil)
	if window != nil {
		glfw.MakeContextCurrent(window)
		glfw.SwapInterval(1)
		gl.load_up_to(4, 1, glfw.gl_set_proc_address)
	}
	return window
}

render_still :: proc(v: ^View, s: ^State, w, h: i32, path: string) -> bool {
	out_tex, out_fbo: u32
	gl.GenTextures(1, &out_tex)
	gl.BindTexture(gl.TEXTURE_2D, out_tex)
	gl.TexImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, nil)
	gl.GenFramebuffers(1, &out_fbo)
	gl.BindFramebuffer(gl.FRAMEBUFFER, out_fbo)
	gl.FramebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, out_tex, 0)

	view_draw_to(v, s, w, h, out_fbo)

	pixels := make([]u8, int(w * h * 4))
	defer delete(pixels)
	gl.BindFramebuffer(gl.FRAMEBUFFER, out_fbo)
	gl.ReadPixels(0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, raw_data(pixels))

	stbi.flip_vertically_on_write(true)
	cpath := strings.clone_to_cstring(path)
	defer delete(cpath)
	ok := stbi.write_png(cpath, w, h, 4, raw_data(pixels), c.ptrdiff_t(w * 4)) != 0

	gl.DeleteFramebuffers(1, &out_fbo)
	gl.DeleteTextures(1, &out_tex)
	return ok
}

main :: proc() {
	for arg in os.args[1:] {
		if arg == "-h" || arg == "--help" {
			fmt.println(USAGE)
			return
		}
	}
	options, ok := parse_options(os.args[1:])
	if !ok {
		os.exit(1)
	}

	window := open_window(options.render == "")
	if window == nil {
		fmt.eprintln("cannot open a window")
		os.exit(1)
	}
	defer glfw.Terminate()

	state := new(State)
	defer free(state)
	state_init(state)
	if options.has_dim {
		state.dim = options.dim
		state.dim_goal = options.dim
	}
	state.aim = options.aim
	state.aim_goal = options.aim
	if options.has_cam {
		state.cam = options.cam
		state.cam_goal = options.cam
	}
	state.prism_rot = options.rot

	fb_w, fb_h := glfw.GetFramebufferSize(window)
	if options.render != "" {
		fb_w, fb_h = WIN_W, WIN_H
	}
	view := new(View)
	defer free(view)
	if !view_init(view, fb_w, fb_h) {
		os.exit(1)
	}

	if options.render != "" {
		if !render_still(view, state, fb_w, fb_h, options.render) {
			fmt.eprintfln("cannot write %s", options.render)
			os.exit(1)
		}
		return
	}

	socket, err := net.make_bound_udp_socket(net.IP4_Loopback, options.port)
	if err != nil {
		fmt.eprintfln("cannot listen on port %d (%v)", options.port, err)
		os.exit(1)
	}
	defer net.close(socket)

	glfw.SetWindowUserPointer(window, state)
	glfw.SetScrollCallback(window, scroll_callback)
	glfw.SetKeyCallback(window, key_callback)

	inbox := new(Inbox)
	defer free(inbox)
	listener := Listener {
		socket    = socket,
		sc_target = {address = net.IP4_Loopback, port = options.sc_port},
		inbox     = inbox,
	}
	thread.create_and_start_with_poly_data(&listener, listen)
	fmt.printfln(
		"prism: listening on port %d, forwarding Orca OSC to SuperCollider on port %d",
		options.port,
		options.sc_port,
	)

	last := time.tick_now()
	prev_x, prev_y := glfw.GetCursorPos(window)

	for !glfw.WindowShouldClose(window) {
		dt := clamp(time.duration_seconds(time.tick_lap_time(&last)), 0.001, 0.05)

		for {
			msg, has := inbox_pop(inbox)
			if !has {
				break
			}
			apply_message(state, msg)
		}

		cx, cy := glfw.GetCursorPos(window)
		if glfw.GetMouseButton(window, glfw.MOUSE_BUTTON_LEFT) == glfw.PRESS {
			dx := f32(cx - prev_x)
			dy := f32(cy - prev_y)
			shift :=
				glfw.GetKey(window, glfw.KEY_LEFT_SHIFT) == glfw.PRESS ||
				glfw.GetKey(window, glfw.KEY_RIGHT_SHIFT) == glfw.PRESS
			if shift {
				state.aim_drag.x = clamp(state.aim_drag.x + dx * 0.004, -1.0, 1.0)
				state.aim_drag.y = clamp(state.aim_drag.y - dy * 0.004, -1.0, 1.0)
			} else {
				state.cam_drag.x = clamp(state.cam_drag.x - dx * 0.0045, -1.52, 1.52)
				state.cam_drag.y = clamp(state.cam_drag.y + dy * 0.0045, -1.18, 1.18)
			}
		}
		prev_x, prev_y = cx, cy

		state_update(state, f32(dt))
		view_hot_reload(view, dt)

		w, h := glfw.GetFramebufferSize(window)
		view_draw(view, state, w, h)
		glfw.SwapBuffers(window)
		glfw.PollEvents()
		free_all(context.temp_allocator)
	}
}
