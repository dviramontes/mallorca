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
                           spotlight brightness, aim (i=center), room bloom and reverb
    =c3 yaw pitch zoom     camera offset (i=reference angle)

Controls:
    Drag         orbit camera
    Shift+Drag   aim spotlight
    Scroll       zoom
    1-5          pulse lower prism bands 0-4
    Shift+1-7    pulse upper prism bands 0-6
    H            toggle 4x4 step HUD
    R            reset camera and spotlight
    Escape       quit

Options:
    --port=57130 --sc-port=57120`

Options :: struct {
	port:    int,
	sc_port: int,
	render:  string,
}

parse_options :: proc(args: []string) -> (o: Options, ok: bool) {
	o = {57130, 57120, ""}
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
		}
		if !good {
			fmt.eprintfln("cannot use %s", arg)
			return o, false
		}
	}
	return o, true
}

state_init :: proc(s: ^State) {
	s.lamp = 1.0
	s.lamp_goal = 1.0
	s.space = 0.32
	s.space_goal = 0.32
	s.cam = {0, 0, 1}
	s.cam_goal = {0, 0, 1}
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
		s.aim_goal.x = (f32(msg.ints[1]) - 18.0) / 17.0
		s.aim_goal.y = (f32(msg.ints[2]) - 18.0) / 17.0
		s.space_goal = f32(msg.ints[3]) / 35.0
	case 'c':
		s.cam_goal.x = (f32(msg.ints[0]) - 18.0) / 17.0 * 0.55
		s.cam_goal.y = (f32(msg.ints[1]) - 18.0) / 17.0 * 0.35
		s.cam_goal.z = 0.70 + (f32(msg.ints[2]) / 35.0) * 0.70
	case 'a':
		for i in 0 ..< min(msg.count, 4) {
			s.audio_goal[i] = clamp(msg.floats[i], 0.0, 2.0)
		}
	}
}

state_update :: proc(s: ^State, dt: f32) {
	s.time += dt
	ease := 1.0 - math.exp(-dt * 6.5)
	audio_ease := 1.0 - math.exp(-dt * 18.0)

	s.lamp += (s.lamp_goal - s.lamp) * ease
	s.aim += (s.aim_goal - s.aim) * ease
	s.space += (s.space_goal - s.space) * ease
	s.cam += (s.cam_goal - s.cam) * ease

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
		s.cam_drag.z = clamp(s.cam_drag.z + f32(yoff) * 0.04, -0.45, 0.75)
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
				state.aim_drag.x = clamp(state.aim_drag.x + dx * 0.003, -1.0, 1.0)
				state.aim_drag.y = clamp(state.aim_drag.y + dy * 0.003, -1.0, 1.0)
			} else {
				state.cam_drag.x = clamp(state.cam_drag.x - dx * 0.003, -0.75, 0.75)
				state.cam_drag.y = clamp(state.cam_drag.y + dy * 0.003, -0.45, 0.45)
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
