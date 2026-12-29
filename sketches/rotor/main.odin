package main

import "base:runtime"
import "core:fmt"
import "core:net"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import gl "vendor:OpenGL"
import "vendor:glfw"
import ma "vendor:miniaudio"

USAGE :: `rotor: played live by Mallorca. The object is the last beat of the sound.

    just sketch rotor      then press Space in Mallorca

Messages, with every value from 0 to z (35):

    =r5 note a b c shape   a new figure. note counts semitones from C1. a, b and c are
                           harmonics (0 is off). b turns against the others, so a=1 b=2
                           draws 1 + 2 = 3 points. shape is one of hold, swell, waist,
                           beads, gate, decay and silence.
    =d4 step density chaos burst
                           rolls the dice for one of 16 steps. chaos 0 repeats the bar, and
                           more mutates it. burst splits hits into ratchets and starts rolls.
    =w3 heat fold space    bends the figure's sines, folds them, adds a room
    =x2 slice length       loops the last moment. slice counts 64ths of a beat, length
                           counts Orca frames.
    =v7 slice length pitch speed grain scatter level
                           a cloud of grains from the sample. slice is a 16th of it. For
                           pitch and speed, c is as recorded. speed 0 is frozen.
    =m2 voice duck         how loud the voice is, from the dice and from =v7, and how far
                           everything else dips under it. Starts at oi. voice 0 is silent.
    =h1 force              a kick that also spins the rotors
    =c3 turn zoom ink      the camera. turn i (18) faces the figure, 0 and z see its sides

Drag to turn the figure, Escape quits. A figure fades after 8 beats without a new =r.
Set --bpm to match Mallorca, because OSC does not carry the tempo.

Options:
    --port=57130 --bpm=120 --points=1000000 --device=NAME
    --sample=samples/149090__creativeheroes__control-vocoder.wav --from=0 --to=1.25`

Options :: struct {
	port:   int,
	bpm:    f64,
	points: int,
	device: string,
	sample: string,
	span:   [2]f64,
}

SAMPLE :: "samples/149090__creativeheroes__control-vocoder.wav"

parse_options :: proc(args: []string) -> (o: Options, ok: bool) {
	o = {57130, 120, 1_000_000, "", SAMPLE, {0, 1.25}}
	for arg in args {
		name, _, value := strings.partition(arg, "=")
		good: bool
		switch name {
		case "--port":
			o.port, good = strconv.parse_int(value)
			good &&= o.port > 0 && o.port < 65536
		case "--bpm":
			o.bpm, good = strconv.parse_f64(value)
			good &&= o.bpm >= 45 && o.bpm <= 1000
		case "--points":
			o.points, good = strconv.parse_int(value)
			good &&= o.points > 0 && o.points <= 100_000_000
		case "--sample":
			o.sample, good = value, value != ""
		case "--from":
			o.span[0], good = strconv.parse_f64(value)
			good &&= o.span[0] >= 0
		case "--to":
			o.span[1], good = strconv.parse_f64(value)
			good &&= o.span[1] > 0
		case "--device":
			o.device, good = value, value != ""
		}
		if !good {
			fmt.eprintfln("cannot use %s", arg)
			return o, false
		}
	}
	return o, true
}

audio_callback :: proc "c" (device: ^ma.device, output, input: rawptr, frames: u32) {
	context = runtime.default_context()
	fill((^Engine)(device.pUserData), ([^][2]f32)(output)[:frames])
}

start_audio :: proc(
	ctx: ^ma.context_type,
	device: ^ma.device,
	engine: ^Engine,
	name: string,
) -> bool {
	if ma.context_init(nil, 0, nil, ctx) != .SUCCESS {
		fmt.eprintln("cannot use the sound system")
		return false
	}
	config := ma.device_config_init(.playback)
	config.playback.format = .f32
	config.playback.channels = 2
	config.sampleRate = SR
	config.periodSizeInFrames = CHUNK
	config.periods = 3
	config.dataCallback = audio_callback
	config.pUserData = engine
	if name != "" {
		outputs: [^]ma.device_info
		count: u32
		if ma.context_get_devices(ctx, &outputs, &count, nil, nil) != .SUCCESS {
			fmt.eprintln("cannot list the sound devices")
			return false
		}
		for &info in outputs[:count] {
			if strings.contains(string(cstring(&info.name[0])), name) {
				config.playback.pDeviceID = &info.id
				break
			}
		}
		if config.playback.pDeviceID == nil {
			fmt.eprintfln("no sound device named %s. Choose from:", name)
			for &info in outputs[:count] {
				fmt.eprintfln("    %s", cstring(&info.name[0]))
			}
			return false
		}
	}
	if ma.device_init(ctx, &config, device) != .SUCCESS {
		fmt.eprintln("cannot open the sound device")
		return false
	}
	if ma.device_start(device) != .SUCCESS {
		fmt.eprintln("cannot start the sound device")
		return false
	}
	return true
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
	window := glfw.CreateWindow(W / 2, H / 2, "rotor", nil, nil)
	if window != nil {
		glfw.MakeContextCurrent(window)
		glfw.SwapInterval(1)
		gl.load_up_to(4, 1, glfw.gl_set_proc_address)
	}
	return window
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
	load_shape_sources()
	engine := new(Engine)
	engine_init(engine, options.bpm, u64(time.now()._nsec))
	engine.span = options.span
	engine.sample, ok = load_sample(options.sample)
	if !ok {
		fmt.printfln("no voice, because %s cannot be read", options.sample)
	}

	socket, err := net.make_bound_udp_socket(net.IP4_Loopback, options.port)
	if err != nil {
		fmt.eprintfln(
			"cannot listen on port %d (%v). Close the other rotor, or pass --port=N to both programs.",
			options.port,
			err,
		)
		os.exit(1)
	}
	window := open_window(true)
	if window == nil {
		fmt.eprintln("cannot open a window")
		os.exit(1)
	}
	view := new(View)
	view_init(view, options.points)

	listener := Listener{socket, &engine.inbox}
	thread.create_and_start_with_poly_data(&listener, listen)
	sound := new(ma.context_type)
	device := new(ma.device)
	if !start_audio(sound, device, engine, options.device) {
		os.exit(1)
	}
	fmt.printfln("listening for /r /d /w /x /v /h and /c on port %d", options.port)

	last, slow := time.tick_now(), 0.01
	pointer, _ := glfw.GetCursorPos(window)
	for !glfw.WindowShouldClose(window) {
		snapshot := latest(engine)
		elapsed := int(time.duration_seconds(time.tick_since(snapshot.clock)) * SR)
		now := snapshot.count - CHUNK + min(elapsed, CHUNK) - 1
		w, h := glfw.GetFramebufferSize(window)
		s := min(f32(w) / W, f32(h) / H)
		size := [2]i32{i32(W * s), i32(H * s)}
		gl.BindFramebuffer(gl.FRAMEBUFFER, 0)
		gl.ClearColor(0, 0, 0, 1)
		gl.Clear(gl.COLOR_BUFFER_BIT)
		draw(
			view,
			snapshot,
			&engine.ring,
			now,
			0,
			{(w - size.x) / 2, (h - size.y) / 2, size.x, size.y},
		)
		glfw.SwapBuffers(window)
		glfw.PollEvents()
		free_all(context.temp_allocator)

		if glfw.GetKey(window, glfw.KEY_ESCAPE) == glfw.PRESS {
			glfw.SetWindowShouldClose(window, true)
		}
		x, _ := glfw.GetCursorPos(window)
		if glfw.GetMouseButton(window, glfw.MOUSE_BUTTON_LEFT) == glfw.PRESS {
			sync.atomic_store(&engine.drag, engine.drag + (x - pointer) * 0.4)
		}
		pointer = x

		took := time.duration_seconds(time.tick_lap_time(&last))
		slow = slow * 0.97 + min(took, 0.05) * 0.03
		if slow > 0.021 {
			view.points, slow =
				max(int(f64(view.points) * 0.85), min(300_000, options.points)), 0.017
		} else if slow < 0.0175 {
			view.points = min(int(f64(view.points) * 1.002) + 1, options.points)
		}
	}
	ma.device_uninit(device)
	ma.context_uninit(sound)
	glfw.Terminate()
	if engine.overruns > 0 {
		fmt.printfln(
			"%d chunks of sound took too long, the slowest %v",
			engine.overruns,
			engine.slowest,
		)
	}
}
