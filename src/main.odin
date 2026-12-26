package main

import k2 "../karl2d"
import orca "core"
import "core:fmt"
import "core:math"
import "core:math/rand"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import NS "core:sys/darwin/Foundation"
import "p2p"

FONT_DATA :: #load("../assets/JetBrainsMono-Regular.ttf")
FONT_ITALIC_DATA :: #load("../assets/JetBrainsMono-Italic.ttf")

INITIAL_FONT_SIZE :: 32

ZOOM_STEP :: f32(0.1)
ZOOM_MIN :: f32(0.5)
ZOOM_MAX :: f32(3.0)

BORDER_INSET :: 10
BORDER_THICKNESS :: 3

MARGIN :: 24

ADVANCE_EM :: 0.6
LINE_EM :: 1.15

RULER_SPACING :: 8

BLINK_INTERVAL :: 0.53

STATUS_SCALE :: 0.6

status_font :: proc(grid: orca.Grid) -> f32 {
	width_fit := (f32(k2.get_screen_width()) - MARGIN * 2) / f32(grid.width) / ADVANCE_EM
	return width_fit * STATUS_SCALE
}

status_rows :: proc(app: ^App) -> int {
	return 3 if app.p2p_active else 2
}

status_band :: proc(app: ^App, hud: f32) -> f32 {
	return f32(status_rows(app)) * hud * LINE_EM + MARGIN
}

status_row_y :: proc(hud: f32, row: int) -> f32 {
	return f32(k2.get_screen_height()) - f32(row) * hud * LINE_EM - MARGIN
}

BG :: k2.Color{0x17, 0x17, 0x17, 0xff}
FG :: k2.Color{0xf0, 0xf0, 0xf0, 0xff}
DIM :: k2.Color{0x50, 0x50, 0x50, 0xff}
RULER :: k2.Color{0x88, 0x88, 0x88, 0xff}
STATUS :: k2.Color{0xb0, 0xb0, 0xb0, 0xff}
SECONDARY :: k2.Color{0xe3, 0x7f, 0x9a, 0xff}
ARGUMENT_HINT :: k2.Color{0xff, 0xbe, 0x5a, 0xff}
CURSOR_BG :: SECONDARY
CURSOR_FG :: k2.Color{0x17, 0x17, 0x17, 0xff}

OUTPUT_BG :: k2.Color{0xf0, 0xf0, 0xf0, 0xff}
OUTPUT_FG :: k2.Color{0x17, 0x17, 0x17, 0xff}
INPUT :: k2.Color{0x6b, 0xd9, 0xd9, 0xff}
HASTE :: k2.Color{0x3f, 0x9d, 0x9d, 0xff}
LOCKED :: k2.Color{0x70, 0x70, 0x70, 0xff}
PROJECTED :: k2.Color{224, 191, 100, 230}
PROJECTED_BORDER_THICKNESS :: f32(2)

PLAY_BORDER :: k2.Color{0x5d, 0xd0, 0x5d, 0xff}

CONN_OK :: k2.Color{0x3c, 0xb0, 0x43, 0xff}
CONN_BAD :: k2.Color{0xc0, 0x3a, 0x3a, 0xff}
CONN_WAIT :: k2.Color{0xc8, 0x9b, 0x3c, 0xff}
SELECT :: k2.Color{0x2c, 0x3e, 0x63, 0xff}

REMOTE_TINTS :: [?]k2.Color {
	{0xe6, 0x9a, 0x4c, 0xff},
	{0xa7, 0x8b, 0xde, 0xff},
	{0x6c, 0xc2, 0x77, 0xff},
	{0xe0, 0x78, 0xa8, 0xff},
	{0xd9, 0xc0, 0x4a, 0xff},
	{0xd6, 0x6b, 0x5e, 0xff},
}

#assert(len(REMOTE_TINTS) == p2p.TINT_COUNT)

DEFAULT_W :: 57
DEFAULT_H :: 25

DEFAULT_FILE_NAME :: "untitled.orca"

DEFAULT_BPM :: 120
BPM_MIN :: 10
BPM_MAX :: 300

App :: struct {
	grid:         orca.Grid,
	file_name:    string,
	autosave_elapsed: f32,
	cursor_x:     int,
	cursor_y:     int,
	status_msg:   string,
	status_timer: f32,
	repeat:       [len(REPEAT_KEYS)]f32,
	insert_mode:  bool,
	audition:     bool,
	debug:        bool,
	hide_borders: bool,
	programs:     [dynamic]Program_Cell,
	show_guide:   bool,
	zoom:         f32,

	blink:        f32,
	blink_x:      int,
	blink_y:      int,

	sel_active:   bool,
	sel_x:        int,
	sel_y:        int,

	clip_cells:   []u8,
	clip_w:       int,
	clip_h:       int,

	undo:         [dynamic]Undo_Snapshot,

	marks:        []orca.Mark,
	events:       [dynamic]orca.Event,
	tick:         uint,
	bpm:          int,
	playing:      bool,
	accum:        f32,
	dirty:        bool,

	midi:         Midi,
	sus:          [dynamic]Sus_Note,
	udp:          Udp_Output,

	p2p:          p2p.State,
	p2p_active:   bool,
	host:         Host_State,
	host_active:  bool,

	edit_seqs:    []u64,
	edit_seq:     u64,

	view_tint:    int,
}

Undo_Snapshot :: struct {
	cells:    []u8,
	width:    int,
	height:   int,
	cursor_x: int,
	cursor_y: int,
}

UNDO_MAX :: 128

Sus_Note :: struct {
	channel: u8,
	note:    u8,
	frames:  int,
}

frame_seconds :: proc(bpm: int) -> f32 {
	return 60.0 / f32(bpm) / 4.0
}

@(private = "file")
default_nick :: proc() -> string {
	user := os.get_env("USER", context.temp_allocator)
	if user == "" {
		user = "player"
	}
	hex := "0123456789abcdef"
	suffix: [4]u8
	for i in 0 ..< 4 {
		suffix[i] = hex[rand.int_max(16)]
	}
	return fmt.tprintf("%s-%s", user, string(suffix[:]))
}

sketch_grid :: proc(data: []u8) -> (orca.Grid, orca.Parse_Error) {
	grid, err := orca.parse_field(data)
	if err == .No_Rows {
		return orca.make_grid(DEFAULT_W, DEFAULT_H), .None
	}
	return grid, err
}

main :: proc() {
	when MALLORCA_PROFILE {
		prof_boot = prof_now()
	}
	app: App

	debug := false
	net_spike := false
	net_host := false
	headless := false
	room := ""
	osc_port := OSC_DEFAULT_PORT
	cli: p2p.Cli_Opts
	has_create := false
	has_join := false
	room_flag_seen := false
	nick_set := false

	for arg in os.args[1:] {
		when MALLORCA_PROFILE {
			if prof_parse_arg(arg) {
				continue
			}
		}
		switch {
		case arg == "--debug":
			debug = true
		case arg == "--create-room":
			has_create = true
		case strings.has_prefix(arg, "--join-room="):
			has_join = true
			cli.join_hash = arg[len("--join-room="):]
		case strings.has_prefix(arg, "--room-name="):
			cli.room_name = arg[len("--room-name="):]
			room_flag_seen = true
		case strings.has_prefix(arg, "--nick="):
			cli.nick = arg[len("--nick="):]
			nick_set = true
			room_flag_seen = true
		case arg == "--private":
			cli.private = true
			room_flag_seen = true
		case arg == "--no-mdns":
			cli.no_mdns = true
			room_flag_seen = true
		case arg == "--no-dht":
			cli.no_dht = true
			room_flag_seen = true
		case arg == "--no-relay":
			cli.no_relay = true
			room_flag_seen = true
		case strings.has_prefix(arg, "--max-peers="):
			n, ok := strconv.parse_int(arg[len("--max-peers="):])
			if !ok || n < 0 {
				fmt.eprintfln("mallorca: invalid --max-peers value %q", arg)
				os.exit(1)
			}
			cli.max_peers = n
			room_flag_seen = true
		case strings.has_prefix(arg, "--osc-port="):
			n, ok := strconv.parse_int(arg[len("--osc-port="):])
			if !ok || n < 1 || n > 65535 {
				fmt.eprintfln("mallorca: invalid --osc-port value %q", arg)
				os.exit(1)
			}
			osc_port = n
		case arg == "--net-spike":
			net_spike = true
		case arg == "--net-host":
			net_host = true
		case arg == "--headless":
			headless = true
		case strings.has_prefix(arg, "--room="):
			room = arg[len("--room="):]
		case arg != "" && app.file_name == "":
			app.file_name = arg
		}
	}

	if has_create && has_join {
		fmt.eprintln("mallorca: --create-room and --join-room are mutually exclusive")
		os.exit(1)
	}
	p2p_requested := has_create || has_join
	if net_host && p2p_requested {
		fmt.eprintln("mallorca: --net-host and --create-room/--join-room are mutually exclusive")
		os.exit(1)
	}
	if room != "" && !net_host {
		fmt.eprintln("mallorca: --room has no effect without --net-host (running as local client)")
	}
	if net_spike {
		run_net_spike()
		return
	}
	if net_host && headless {
		run_net_host(debug, room, osc_port)
		return
	}
	if !p2p_requested && room_flag_seen {
		fmt.eprintln("mallorca: room flags require --create-room or --join-room")
		os.exit(1)
	}
	if !nick_set {
		cli.nick = default_nick()
	}

	app.debug = debug

	if net_host {
		st, ok := host_connect(room)
		app.host = st
		app.host_active = true
		app.view_tint = HOST_VIEW
		if ok {
			fmt.printfln(
				"mallorca: hosting room %s — http://localhost:4000/room/%s",
				st.room,
				st.room,
			)
		} else {
			fmt.eprintln("mallorca: could not reach the server; running offline")
		}
	}

	if p2p_requested {
		when MALLORCA_PROFILE {
			t_open := prof_now()
		}
		st, ok := p2p.start(cli)
		when MALLORCA_PROFILE {
			prof_open_us = prof_us_since(t_open)
		}
		if !ok {
			fmt.eprintfln("mesh: %s", p2p.last_error_string())
			os.exit(1)
		}
		app.p2p = st
		app.p2p_active = true
		app.view_tint = HOST_VIEW
	}

	if app.file_name != "" {
		data, read_err := os.read_entire_file_from_path(app.file_name, context.allocator)
		if read_err != nil {
			fmt.eprintfln("mallorca: cannot read %q: %v", app.file_name, read_err)
			if app.p2p_active {
				p2p.shutdown(&app.p2p)
			}
			os.exit(1)
		}
		g, err := sketch_grid(data)
		delete(data)
		if err != .None {
			fmt.eprintfln("mallorca: failed to load %q: %v", app.file_name, err)
			if app.p2p_active {
				p2p.shutdown(&app.p2p)
			}
			os.exit(1)
		}
		app.grid = g
	} else {
		app.grid = orca.make_grid(DEFAULT_W, DEFAULT_H)
	}
	app.marks = orca.make_marks(app.grid)
	app.edit_seqs = make([]u64, len(app.grid.cells))
	app.bpm = DEFAULT_BPM
	app.zoom = 1
	app.dirty = true
	app.midi = midi_init(debug)
	app.udp = udp_init(debug, osc_port)

	defer orca.destroy_grid(&app.grid)
	defer delete(app.marks)
	defer delete(app.edit_seqs)
	defer delete(app.events)
	defer delete(app.programs)
	defer delete(app.clip_cells)
	defer delete(app.sus)
	defer clear_undo(&app)
	defer udp_shutdown(&app.udp)
	defer midi_shutdown(&app.midi)
	defer if app.host_active {
		host_shutdown(&app.host)
	}
	defer if app.p2p_active {
		p2p.shutdown(&app.p2p)
	}
	defer if app.status_msg != "" {
		delete(app.status_msg)
	}

	window_w := MARGIN * 2 + app.grid.width * (INITIAL_FONT_SIZE * 3 / 5)
	window_h :=
		MARGIN * 2 +
		app.grid.height * (INITIAL_FONT_SIZE * 23 / 20) +
		int(math.ceil(f32(2 * INITIAL_FONT_SIZE * STATUS_SCALE * LINE_EM + MARGIN)))
	k2.init(window_w, window_h, "mallorca", {window_mode = .Windowed_Resizable})
	defer k2.shutdown()
	set_dock_icon()
	setup_menu_bar()
	when MALLORCA_PROFILE {
		prof_init_us = prof_us_since(prof_boot)
		prof_run_start = prof_now()
		if prof_run_seconds > 0 && !prof_no_play && !app.playing {
			toggle_play(&app)
		}
	}

	font := k2.load_dynamic_font_from_bytes(FONT_DATA)
	defer k2.destroy_font(font)
	font_italic := k2.load_dynamic_font_from_bytes(FONT_ITALIC_DATA)
	defer k2.destroy_font(font_italic)

	for {
		// Drain AppKit and OpenGL temporaries each frame to bound idle memory use.
		pool := NS.AutoreleasePool.alloc()->init()
		when MALLORCA_PROFILE {
			t_frame := prof_now()
		}

		quit := !k2.update() || (ctrl_held() && k2.key_went_down(.Q))
		when MALLORCA_PROFILE {
			if prof_run_expired() {
				quit = true
			}
		}
		if !quit {
			handle_input(&app)
			if app.host_active {
				host_poll(&app.host)
			}
			if app.p2p_active {
				when MALLORCA_PROFILE {
					t_poll := prof_now()
				}
				p2p.poll(&app.p2p)
				when MALLORCA_PROFILE {
					prof_record(&prof_poll, prof_since(t_poll))
					t_roster := prof_now()
				}
				apply_roster(
					&app,
					p2p.roster_tick(
						&app.p2p,
						app.grid,
						app.tick,
						app.edit_seqs,
						app.bpm,
						app.playing,
						BPM_MIN,
						BPM_MAX,
					),
				)
				when MALLORCA_PROFILE {
					prof_record(&prof_roster, prof_since(t_roster))
				}
				if _, still_there := viewed_sim(&app); app.view_tint != HOST_VIEW && !still_there {
					app.view_tint = HOST_VIEW
				}
			}
			update_sim(&app)
			update_autosave(&app, k2.get_frame_time())
			update_blink(&app)
			tick_status(&app)

			view, has_view := viewed_sim(&app)
			disp := view.grid if has_view else app.grid
			hud := status_font(disp)
			layout := compute_layout(disp, status_band(&app, hud), app.zoom)
			k2.clear(BG)
			draw_border(&app, disp, layout)
			if has_view {
				draw_grid(view.grid, view.marks, font, layout, remote_tint(view.tint))
			} else {
				draw_selection(&app, layout)
				if app.p2p_active && len(app.p2p.sims) > 0 {
					draw_jam_grid(&app, font, layout)
				} else {
					draw_grid(app.grid, app.marks, font, layout, FG)
				}
				if !app.hide_borders && !app.dirty {
					draw_program_borders(app.programs[:], app.grid.width, layout)
				}
				draw_cursor(&app, font, layout)
			}
			draw_legend(hud, &app, font, layout)
			draw_room_status(hud, &app, font, layout)
			draw_status(hud, &app, font, layout)
			draw_hover_readout(
				hud,
				disp,
				view.marks if has_view else app.marks,
				font_italic,
				layout,
				app.cursor_x,
				app.cursor_y,
				!has_view,
			)
			draw_conn(&app)
			draw_operator_overview(&app, font)
			k2.present()

			free_all(context.temp_allocator)
		}

		pool->drain()
		when MALLORCA_PROFILE {
			if !quit {
				prof_record(&prof_frame, prof_since(t_frame))
			}
		}
		if quit {
			flush_notes(&app.midi, &app.sus)
			break
		}
	}

	when MALLORCA_PROFILE {
		prof_dump()
	}
}

REPEAT_KEYS :: [?]k2.Keyboard_Key{.Left, .Right, .Up, .Down, .Backspace}
REPEAT_DELAY :: 0.35
REPEAT_RATE :: 0.05
AUDITION_NOTE :: u8(60)

ctrl_held :: proc() -> bool {
	return(
		k2.key_is_held(.Left_Control) ||
		k2.key_is_held(.Right_Control) ||
		k2.key_is_held(.Left_Super) ||
		k2.key_is_held(.Right_Super) \
	)
}

shift_held :: proc() -> bool {
	return k2.key_is_held(.Left_Shift) || k2.key_is_held(.Right_Shift)
}

key_repeats :: proc(app: ^App, slot: int, key: k2.Keyboard_Key) -> bool {
	if k2.key_went_down(key) {
		app.repeat[slot] = 0
		return true
	}
	if !k2.key_is_held(key) {
		app.repeat[slot] = 0
		return false
	}
	app.repeat[slot] += k2.get_frame_time()
	if app.repeat[slot] > REPEAT_DELAY {
		app.repeat[slot] -= REPEAT_RATE
		return true
	}
	return false
}

Glyph_Key :: struct {
	key:     k2.Keyboard_Key,
	base:    u8,
	shifted: u8,
}

GLYPH_KEYS :: [?]Glyph_Key {
	{.N0, '0', 0},
	{.N1, '1', '!'},
	{.N2, '2', 0},
	{.N3, '3', '#'},
	{.N4, '4', '$'},
	{.N5, '5', '%'},
	{.N6, '6', 0},
	{.N7, '7', 0},
	{.N8, '8', '*'},
	{.N9, '9', 0},
	{.Semicolon, ';', ':'},
	{.Equal, '=', 0},
	{.Slash, 0, '?'},
	{.NP_Multiply, '*', '*'},
}

handle_input :: proc(app: ^App) {
	if ctrl_held() && k2.key_went_down(.G) {
		app.show_guide = !app.show_guide
		if app.show_guide && app.audition {
			midi_note_off(&app.midi, 0, AUDITION_NOTE)
			app.audition = false
		}
		return
	}
	if app.show_guide {
		if k2.key_went_down(.Escape) {
			app.show_guide = false
		}
		return
	}

	held := k2.key_is_held(.Enter)
	if held && !app.audition {
		midi_note_on(&app.midi, 0, AUDITION_NOTE, 100)
		app.audition = true
	} else if !held && app.audition {
		midi_note_off(&app.midi, 0, AUDITION_NOTE)
		app.audition = false
	}

	if (app.p2p_active || app.host_active) && k2.key_went_down(.Backtick) {
		cycle_view(app, -1 if shift_held() else +1)
	}

	if _, viewing := viewed_sim(app); viewing {
		if k2.key_went_down(.Space) {
			toggle_play(app)
		}
		return
	}

	if ctrl_held() {
		handle_shortcuts(app)
		return
	}

	shift := shift_held()

	if k2.mouse_button_went_down(.Left) {
		hud := status_font(app.grid)
		layout := compute_layout(app.grid, status_band(app, hud), app.zoom)
		click_cell(app, layout, k2.get_mouse_position())
	}

	mdx, mdy := 0, 0
	if key_repeats(app, 0, .Left) {mdx -= 1}
	if key_repeats(app, 1, .Right) {mdx += 1}
	if key_repeats(app, 2, .Up) {mdy -= 1}
	if key_repeats(app, 3, .Down) {mdy += 1}
	if mdx != 0 || mdy != 0 {
		if shift {
			begin_selection(app)
		} else {
			app.sel_active = false
		}
		app.cursor_x = clamp(app.cursor_x + mdx, 0, app.grid.width - 1)
		app.cursor_y = clamp(app.cursor_y + mdy, 0, app.grid.height - 1)
	}

	if shift {
		if k2.key_went_down(.Comma) {adjust_bpm(app, -1)}
		if k2.key_went_down(.Period) {adjust_bpm(app, +1)}
	}

	if k2.key_went_down(.Tab) {
		app.insert_mode = !app.insert_mode
		set_status(app, fmt.aprintf("insert %s", "on" if app.insert_mode else "off"))
	}

	if key_repeats(app, 4, .Backspace) {
		if app.insert_mode {
			app.cursor_x = max(app.cursor_x - 1, 0)
		}
		clear_cell(app)
	}
	if k2.key_went_down(.Delete) || (k2.key_went_down(.Period) && !shift) {
		clear_cell(app)
	}

	if k2.key_went_down(.Space) {
		toggle_play(app)
	}

	for key in k2.Keyboard_Key.A ..= k2.Keyboard_Key.Z {
		if k2.key_went_down(key) {
			glyph := u8(key)
			if !shift {
				glyph += 'a' - 'A'
			}
			put_glyph(app, glyph)
		}
	}

	for gk in GLYPH_KEYS {
		if k2.key_went_down(gk.key) {
			glyph := gk.shifted if shift else gk.base
			if glyph != 0 {
				put_glyph(app, glyph)
			}
		}
	}
}

handle_shortcuts :: proc(app: ^App) {
	if k2.key_went_down(.B) {
		app.hide_borders = !app.hide_borders
		set_status(app, fmt.aprintf("program borders %s", "off" if app.hide_borders else "on"))
	}
	if k2.key_went_down(.Equal) {adjust_zoom(app, +ZOOM_STEP)}
	if k2.key_went_down(.Minus) {adjust_zoom(app, -ZOOM_STEP)}
	if k2.key_went_down(.Left) {resize_grid_by(app, -1, 0)}
	if k2.key_went_down(.Right) {resize_grid_by(app, +1, 0)}
	if k2.key_went_down(.Up) {resize_grid_by(app, 0, -1)}
	if k2.key_went_down(.Down) {resize_grid_by(app, 0, +1)}
	if k2.key_went_down(.S) {save(app)}
	if k2.key_went_down(.F) {
		flush_notes(&app.midi, &app.sus)
		step_tick(app)
	}
	if k2.key_went_down(.C) {copy_selection(app)}
	if k2.key_went_down(.X) {cut_selection(app)}
	if k2.key_went_down(.V) {paste_clip(app)}
	if k2.key_went_down(.A) {select_all(app)}
	if k2.key_went_down(.Z) {undo(app)}
	if k2.key_went_down(.R) && app.p2p_active {
		system_clipboard_write(app.p2p.hash)
		set_status(app, fmt.aprintf("room id copied"))
	}
}

adjust_zoom :: proc(app: ^App, delta: f32) {
	app.zoom = clamp(app.zoom + delta, ZOOM_MIN, ZOOM_MAX)
	set_status(app, fmt.aprintf("zoom %.0f%%", app.zoom * 100))
}

toggle_play :: proc(app: ^App) {
	app.playing = !app.playing
	app.accum = 0
	if !app.playing {
		flush_notes(&app.midi, &app.sus)
	}
	if app.p2p_active {
		p2p.share_transport(&app.p2p, app.bpm, app.playing)
	}
	set_status(app, fmt.aprintf("%s", "playing" if app.playing else "paused"))
}

HOST_VIEW :: -1

Remote_View :: struct {
	grid:  orca.Grid,
	marks: []orca.Mark,
	name:  string,
	tint:  int,
	tick:  uint,
}

viewed_sim :: proc(app: ^App) -> (view: Remote_View, ok: bool) {
	if app.view_tint == HOST_VIEW {
		return
	}
	if app.host_active {
		for _, sim in app.host.sims {
			if sim.tint == app.view_tint {
				return Remote_View{sim.grid, sim.marks, sim.name, sim.tint, sim.tick}, true
			}
		}
		return
	}
	if app.p2p_active {
		for _, sim in app.p2p.sims {
			if sim.view_id == app.view_tint {
				return Remote_View{sim.grid, sim.marks, sim.name, sim.tint, sim.tick}, true
			}
		}
	}
	return
}

remote_tint :: proc(tint: int) -> k2.Color {
	tints := REMOTE_TINTS
	return tints[tint %% len(tints)]
}

cycle_view :: proc(app: ^App, dir: int) {
	if !app.p2p_active && !app.host_active {
		return
	}
	ids := make([dynamic]int, context.temp_allocator)
	append(&ids, HOST_VIEW)
	if app.host_active {
		for _, sim in app.host.sims {
			append(&ids, sim.tint)
		}
	} else {
		for _, sim in app.p2p.sims {
			append(&ids, sim.view_id)
		}
	}
	slice.sort(ids[:])

	cur := 0
	for id, i in ids {
		if id == app.view_tint {
			cur = i
			break
		}
	}
	app.view_tint = ids[(cur + dir + len(ids)) %% len(ids)]

	if sim, ok := viewed_sim(app); ok {
		name := sim.name if sim.name != "" else "player"
		set_status(app, fmt.aprintf("viewing %s (read-only)", name))
	} else {
		set_status(app, fmt.aprintf("viewing your grid"))
	}
}

touch_edit_seq :: proc(app: ^App, x, y: int) {
	if x < 0 || y < 0 || x >= app.grid.width || y >= app.grid.height {
		return
	}
	if len(app.edit_seqs) != len(app.grid.cells) {
		return
	}
	app.edit_seq += 1
	app.edit_seqs[y * app.grid.width + x] = app.edit_seq
}

resize_edit_seqs :: proc(app: ^App, old_w, old_h: int) {
	old := app.edit_seqs
	app.edit_seqs = make([]u64, len(app.grid.cells))
	if len(old) > 0 && old_w > 0 && old_h > 0 {
		w := min(old_w, app.grid.width)
		h := min(old_h, app.grid.height)
		for y in 0 ..< h {
			for x in 0 ..< w {
				oi := y * old_w + x
				if oi < len(old) {
					app.edit_seqs[y * app.grid.width + x] = old[oi]
				}
			}
		}
	}
	delete(old)
}

put_glyph :: proc(app: ^App, glyph: u8) {
	push_undo(app)
	orca.grid_set(app.grid, app.cursor_x, app.cursor_y, glyph)
	touch_edit_seq(app, app.cursor_x, app.cursor_y)
	app.sel_active = false
	app.dirty = true
	if app.insert_mode {
		app.cursor_x = min(app.cursor_x + 1, app.grid.width - 1)
	}
}

clear_cell :: proc(app: ^App) {
	push_undo(app)
	x0, y0, x1, y1 := selection_rect(app)
	for y in y0 ..= y1 {
		for x in x0 ..= x1 {
			orca.grid_set(app.grid, x, y, orca.EMPTY_GLYPH)
			touch_edit_seq(app, x, y)
		}
	}
	app.dirty = true
}

adjust_bpm :: proc(app: ^App, d: int) {
	app.bpm = clamp(app.bpm + d, BPM_MIN, BPM_MAX)
	if app.p2p_active {
		p2p.share_transport(&app.p2p, app.bpm, app.playing)
	}
	set_status(app, fmt.aprintf("%d bpm", app.bpm))
}

begin_selection :: proc(app: ^App) {
	if !app.sel_active {
		app.sel_active = true
		app.sel_x = app.cursor_x
		app.sel_y = app.cursor_y
		if app.debug {
			fmt.eprintfln("select: anchor at (%d,%d)", app.sel_x, app.sel_y)
		}
	}
}

selection_rect :: proc(app: ^App) -> (x0, y0, x1, y1: int) {
	if !app.sel_active {
		return app.cursor_x, app.cursor_y, app.cursor_x, app.cursor_y
	}
	return min(
		app.sel_x,
		app.cursor_x,
	), min(app.sel_y, app.cursor_y), max(app.sel_x, app.cursor_x), max(app.sel_y, app.cursor_y)
}

select_all :: proc(app: ^App) {
	app.sel_active = true
	app.sel_x, app.sel_y = 0, 0
	app.cursor_x = app.grid.width - 1
	app.cursor_y = app.grid.height - 1
}

copy_selection :: proc(app: ^App) {
	x0, y0, x1, y1 := selection_rect(app)
	w, h := x1 - x0 + 1, y1 - y0 + 1
	delete(app.clip_cells)
	app.clip_cells = make([]u8, w * h)
	app.clip_w, app.clip_h = w, h
	for y in 0 ..< h {
		for x in 0 ..< w {
			app.clip_cells[y * w + x] = orca.grid_get(app.grid, x0 + x, y0 + y)
		}
	}
	system_clipboard_write(clip_to_text(app, context.temp_allocator))
	if app.debug {
		fmt.eprintfln(
			"copy: sel_active=%v rect=(%d,%d)-(%d,%d) -> %dx%d %q",
			app.sel_active,
			x0,
			y0,
			x1,
			y1,
			w,
			h,
			string(app.clip_cells),
		)
	}
	set_status(app, fmt.aprintf("copied %dx%d", w, h))
}

cut_selection :: proc(app: ^App) {
	copy_selection(app)
	push_undo(app)
	x0, y0, x1, y1 := selection_rect(app)
	for y in y0 ..= y1 {
		for x in x0 ..= x1 {
			orca.grid_set(app.grid, x, y, orca.EMPTY_GLYPH)
			touch_edit_seq(app, x, y)
		}
	}
	app.sel_active = false
	app.dirty = true
	set_status(app, fmt.aprintf("cut %dx%d", app.clip_w, app.clip_h))
}

clip_to_text :: proc(app: ^App, allocator := context.allocator) -> string {
	b: strings.Builder
	strings.builder_init(&b, allocator)
	for y in 0 ..< app.clip_h {
		if y > 0 {
			strings.write_byte(&b, '\n')
		}
		strings.write_bytes(&b, app.clip_cells[y * app.clip_w:y * app.clip_w + app.clip_w])
	}
	return strings.to_string(b)
}

paste_clip :: proc(app: ^App) {
	if text, ok := system_clipboard_read(context.temp_allocator); ok {
		if app.debug {
			fmt.eprintfln(
				"paste: system clipboard %q at cursor=(%d,%d)",
				text,
				app.cursor_x,
				app.cursor_y,
			)
		}
		paste_text(app, text)
		return
	}
	if app.debug {
		fmt.eprintfln(
			"paste: internal clip=%dx%d at cursor=(%d,%d) %q",
			app.clip_w,
			app.clip_h,
			app.cursor_x,
			app.cursor_y,
			string(app.clip_cells),
		)
	}
	if app.clip_w == 0 {
		set_status(app, fmt.aprintf("nothing to paste"))
		return
	}
	push_undo(app)
	for y in 0 ..< app.clip_h {
		for x in 0 ..< app.clip_w {
			gx, gy := app.cursor_x + x, app.cursor_y + y
			orca.grid_set(app.grid, gx, gy, app.clip_cells[y * app.clip_w + x])
			touch_edit_seq(app, gx, gy)
		}
	}
	app.sel_active = false
	app.dirty = true
	set_status(app, fmt.aprintf("pasted %dx%d", app.clip_w, app.clip_h))
}

paste_text :: proc(app: ^App, text: string) {
	push_undo(app)
	x, y := app.cursor_x, app.cursor_y
	lines := 1
	for c in transmute([]u8)text {
		switch c {
		case '\n':
			y += 1
			x = app.cursor_x
			lines += 1
		case '\r':
		case:
			glyph := c if c >= '!' && c <= '~' else orca.EMPTY_GLYPH
			orca.grid_set(app.grid, x, y, glyph)
			touch_edit_seq(app, x, y)
			x += 1
		}
	}
	app.sel_active = false
	app.dirty = true
	set_status(app, fmt.aprintf("pasted %d line%s", lines, "" if lines == 1 else "s"))
}

resize_grid_by :: proc(app: ^App, dw, dh: int) {
	nw := clamp(app.grid.width + dw, 1, orca.MAX_DIM)
	nh := clamp(app.grid.height + dh, 1, orca.MAX_DIM)
	if nw == app.grid.width && nh == app.grid.height {
		return
	}
	push_undo(app)
	old_w, old_h := app.grid.width, app.grid.height
	ng := orca.resize_grid(app.grid, nw, nh)
	orca.destroy_grid(&app.grid)
	app.grid = ng
	delete(app.marks)
	app.marks = orca.make_marks(app.grid)
	resize_edit_seqs(app, old_w, old_h)
	app.cursor_x = clamp(app.cursor_x, 0, nw - 1)
	app.cursor_y = clamp(app.cursor_y, 0, nh - 1)
	app.sel_active = false
	app.dirty = true
	set_status(app, fmt.aprintf("%dx%d", nw, nh))
}

push_undo :: proc(app: ^App) {
	snap := Undo_Snapshot {
		cells    = make([]u8, len(app.grid.cells)),
		width    = app.grid.width,
		height   = app.grid.height,
		cursor_x = app.cursor_x,
		cursor_y = app.cursor_y,
	}
	copy(snap.cells, app.grid.cells)
	append(&app.undo, snap)
	if len(app.undo) > UNDO_MAX {
		delete(app.undo[0].cells)
		ordered_remove(&app.undo, 0)
	}
}

undo :: proc(app: ^App) {
	if len(app.undo) == 0 {
		set_status(app, fmt.aprintf("nothing to undo"))
		return
	}
	snap := pop(&app.undo)
	old_w, old_h := app.grid.width, app.grid.height
	old_cells := make([]u8, len(app.grid.cells), context.temp_allocator)
	copy(old_cells, app.grid.cells)
	resized := snap.width != app.grid.width || snap.height != app.grid.height
	orca.destroy_grid(&app.grid)
	app.grid = orca.Grid {
		cells  = snap.cells,
		width  = snap.width,
		height = snap.height,
	}
	if resized {
		delete(app.marks)
		app.marks = orca.make_marks(app.grid)
		resize_edit_seqs(app, old_w, old_h)
	}
	w := min(old_w, app.grid.width)
	h := min(old_h, app.grid.height)
	for y in 0 ..< h {
		for x in 0 ..< w {
			if old_cells[y * old_w + x] != app.grid.cells[y * app.grid.width + x] {
				touch_edit_seq(app, x, y)
			}
		}
	}
	if resized {
		for y in 0 ..< app.grid.height {
			for x in 0 ..< app.grid.width {
				if x >= old_w || y >= old_h {
					touch_edit_seq(app, x, y)
				}
			}
		}
	}
	app.cursor_x = clamp(snap.cursor_x, 0, app.grid.width - 1)
	app.cursor_y = clamp(snap.cursor_y, 0, app.grid.height - 1)
	app.sel_active = false
	app.dirty = true
	set_status(app, fmt.aprintf("undo (%d left)", len(app.undo)))
}

clear_undo :: proc(app: ^App) {
	for snap in app.undo {
		delete(snap.cells)
	}
	delete(app.undo)
	app.undo = nil
}

MAX_TICKS_PER_FRAME :: 8

step_tick :: proc(app: ^App) {
	orca.run_tick(app.grid, app.marks, app.tick, 0, &app.events)
	advance_notes(&app.midi, &app.sus)
	dispatch_events(&app.midi, &app.sus, &app.udp, app.events[:])
	update_programs(app, true)
	app.tick += 1
	app.dirty = false
}

advance_notes :: proc(midi: ^Midi, sus: ^[dynamic]Sus_Note) {
	i := 0
	for i < len(sus) {
		sus[i].frames -= 1
		if sus[i].frames <= 0 {
			midi_note_off(midi, sus[i].channel, sus[i].note)
			unordered_remove(sus, i)
		} else {
			i += 1
		}
	}
}

dispatch_events :: proc(
	midi: ^Midi,
	sus: ^[dynamic]Sus_Note,
	udp: ^Udp_Output,
	events: []orca.Event,
) {
	for ev in events {
		switch e in ev {
		case orca.Midi_Note_Event:
			note := u8(clamp(int(e.octave) * 12 + int(e.note), 0, 127))
			if e.mono {
				stop_channel(midi, sus, e.channel)
			}
			midi_note_on(midi, e.channel, note, e.velocity)
			append(
				sus,
				Sus_Note{channel = e.channel, note = note, frames = max(int(e.duration), 1)},
			)
		case orca.Midi_CC_Event:
			midi_cc(midi, e.channel, e.control, e.value)
		case orca.Midi_PB_Event:
			midi_pitch_bend(midi, e.channel, e.lsb, e.msb)
		case orca.Osc_Ints_Event:
			osc_send(udp, e)
		case orca.Udp_String_Event:
			chars := e.chars
			udp_send(udp, chars[:int(e.count)])
		}
	}
}

stop_channel :: proc(midi: ^Midi, sus: ^[dynamic]Sus_Note, channel: u8) {
	i := 0
	for i < len(sus) {
		if sus[i].channel == channel {
			midi_note_off(midi, sus[i].channel, sus[i].note)
			unordered_remove(sus, i)
		} else {
			i += 1
		}
	}
}

flush_notes :: proc(midi: ^Midi, sus: ^[dynamic]Sus_Note) {
	for n in sus {
		midi_note_off(midi, n.channel, n.note)
	}
	clear(sus)
}

update_sim :: proc(app: ^App) {
	if app.playing {
		app.accum += k2.get_frame_time()
		frame := frame_seconds(app.bpm)
		ticks := 0
		for app.accum >= frame && ticks < MAX_TICKS_PER_FRAME {
			app.accum -= frame
			step_tick(app)
			if app.host_active {
				host_tick(&app.host, &app.midi, &app.sus, &app.udp)
				host_send_own(&app.host, app.grid, app.tick)
			}
			if app.p2p_active {
				when MALLORCA_PROFILE {
					t_send := prof_now()
				}
				p2p.send_own(&app.p2p, app.grid, app.tick, app.edit_seqs)
				when MALLORCA_PROFILE {
					prof_record(&prof_send, prof_since(t_send))
				}
			}
			ticks += 1
		}
		if app.accum >= frame {
			app.accum = math.mod(app.accum, frame)
		}
	} else if app.dirty {
		orca.preview_marks(app.grid, app.marks, app.tick, 0)
		update_programs(app, false)
		app.dirty = false
		if app.p2p_active {
			p2p.send_own(&app.p2p, app.grid, app.tick, app.edit_seqs)
		}
	}
}

AUTOSAVE_SECONDS :: f32(5)

update_autosave :: proc(app: ^App, elapsed: f32) {
	app.autosave_elapsed += elapsed
	if app.autosave_elapsed >= AUTOSAVE_SECONDS {
		app.autosave_elapsed = 0
		save(app, automatic = true)
	}
}

save :: proc(app: ^App, automatic := false) {
	if app.file_name == "" {
		app.file_name = DEFAULT_FILE_NAME
	}
	data := orca.serialize_field(app.grid, context.temp_allocator)
	err := os.write_entire_file(app.file_name, data)
	if err != nil {
		set_status(app, fmt.aprintf("save failed: %v", err))
	} else if !automatic {
		set_status(app, fmt.aprintf("saved %s", app.file_name))
	}
}

STATUS_MSG_SECONDS :: 2.0

set_status :: proc(app: ^App, msg: string) {
	if app.status_msg != "" {
		delete(app.status_msg)
	}
	app.status_msg = msg
	app.status_timer = STATUS_MSG_SECONDS
}

update_blink :: proc(app: ^App) {
	if app.cursor_x != app.blink_x || app.cursor_y != app.blink_y {
		app.blink = 0
		app.blink_x = app.cursor_x
		app.blink_y = app.cursor_y
	}
	app.blink += k2.get_frame_time()
}

cursor_visible :: proc(app: ^App) -> bool {
	return int(app.blink / BLINK_INTERVAL) % 2 == 0
}

tick_status :: proc(app: ^App) {
	if app.status_timer <= 0 {
		return
	}
	app.status_timer -= k2.get_frame_time()
	if app.status_timer <= 0 && app.status_msg != "" {
		delete(app.status_msg)
		app.status_msg = ""
	}
}

Layout :: struct {
	cell_w:    f32,
	cell_h:    f32,
	font_size: f32,
	origin_x:  f32,
	origin_y:  f32,
}

compute_layout :: proc(grid: orca.Grid, band: f32, zoom: f32) -> Layout {
	avail_w := f32(k2.get_screen_width()) - MARGIN * 2
	avail_h := f32(k2.get_screen_height()) - band - MARGIN * 2
	font_size :=
		min(avail_w / (f32(grid.width) * ADVANCE_EM), avail_h / (f32(grid.height) * LINE_EM)) *
		zoom
	cell_w := font_size * ADVANCE_EM
	cell_h := font_size * LINE_EM
	return Layout {
		cell_w = cell_w,
		cell_h = cell_h,
		font_size = font_size,
		origin_x = MARGIN + (avail_w - cell_w * f32(grid.width)) / 2,
		origin_y = MARGIN + (avail_h - cell_h * f32(grid.height)) / 2,
	}
}

draw_border :: proc(app: ^App, grid: orca.Grid, layout: Layout) {
	if !app.playing && !app.audition {
		return
	}
	rect := k2.Rect {
		layout.origin_x - BORDER_INSET,
		layout.origin_y - BORDER_INSET,
		layout.cell_w * f32(grid.width) + BORDER_INSET * 2,
		layout.cell_h * f32(grid.height) + BORDER_INSET * 2,
	}
	k2.draw_rect_outline(rect, BORDER_THICKNESS, PLAY_BORDER)
}

draw_conn :: proc(app: ^App) {
	color := CONN_BAD
	switch {
	case app.host_active:
		#partial switch app.host.status {
		case .Connected:
			color = CONN_OK
		case .Connecting:
			color = CONN_WAIT
		}
	case app.p2p_active:
		#partial switch app.p2p.status {
		case .Connected:
			color = CONN_OK
		case .Alone:
			color = CONN_WAIT
		}
	case:
		return
	}
	size: f32 = 14
	x := f32(k2.get_screen_width()) - MARGIN - size
	k2.draw_rect(k2.Rect{x, f32(MARGIN), size, size}, color)
}

operator_name :: proc(glyph: u8) -> string {
	switch glyph {
	case 'A':
		return "add"
	case 'a':
		return "add (bang)"
	case 'B':
		return "subtract"
	case 'b':
		return "subtract (bang)"
	case 'C':
		return "clock"
	case 'c':
		return "clock (bang)"
	case 'D':
		return "delay"
	case 'd':
		return "delay (bang)"
	case 'E':
		return "move east"
	case 'e':
		return "move east (bang)"
	case 'F':
		return "if"
	case 'f':
		return "if (bang)"
	case 'G':
		return "generator"
	case 'g':
		return "generator (bang)"
	case 'H':
		return "halt"
	case 'h':
		return "halt (bang)"
	case 'I':
		return "increment"
	case 'i':
		return "increment (bang)"
	case 'J':
		return "jump"
	case 'j':
		return "jump (bang)"
	case 'K':
		return "konkat"
	case 'k':
		return "konkat (bang)"
	case 'L':
		return "lesser"
	case 'l':
		return "lesser (bang)"
	case 'M':
		return "multiply"
	case 'm':
		return "multiply (bang)"
	case 'N':
		return "move north"
	case 'n':
		return "move north (bang)"
	case 'O':
		return "offset (read)"
	case 'o':
		return "offset (read, bang)"
	case 'P':
		return "push"
	case 'p':
		return "push (bang)"
	case 'Q':
		return "query"
	case 'q':
		return "query (bang)"
	case 'R':
		return "random"
	case 'r':
		return "random (bang)"
	case 'S':
		return "move south"
	case 's':
		return "move south (bang)"
	case 'T':
		return "track"
	case 't':
		return "track (bang)"
	case 'U':
		return "euclid"
	case 'u':
		return "euclid (bang)"
	case 'V':
		return "variable"
	case 'v':
		return "variable (bang)"
	case 'W':
		return "move west"
	case 'w':
		return "move west (bang)"
	case 'X':
		return "teleport"
	case 'x':
		return "teleport (bang)"
	case 'Y':
		return "yump"
	case 'y':
		return "yump (bang)"
	case 'Z':
		return "lerp"
	case 'z':
		return "lerp (bang)"
	case '*':
		return "bang"
	case '#':
		return "comment"
	case ':':
		return "midi (note)"
	case '%':
		return "midi (mono)"
	case '!':
		return "midi cc"
	case '?':
		return "pitch bend"
	case ';':
		return "udp"
	case '=':
		return "osc"
	}
	return ""
}

Operator_Overview_Entry :: struct {
	glyph: string,
	text:  string,
}

// Descriptions adapted from the original Hundred Rabbits Orca guide using Orca-c names.
OPERATOR_OVERVIEW :: [?]Operator_Overview_Entry {
	{"A", "add(a b): Sum inputs."},
	{"B", "subtract(a b): Difference of inputs."},
	{"C", "clock(rate mod): Frame modulo."},
	{"D", "delay(rate mod): Bang on modulo."},
	{"E", "east: Move east, or bang."},
	{"F", "if(a b): Bang when inputs match."},
	{"G", "generator(x y len): Write at offset."},
	{"H", "halt: Stop southward operand."},
	{"I", "increment(step mod): Increment below."},
	{"J", "jump(val): Output north operand."},
	{"K", "konkat(len): Read variables."},
	{"L", "less(a b): Output smallest input."},
	{"M", "multiply(a b): Product of inputs."},
	{"N", "north: Move north, or bang."},
	{"O", "read(x y read): Read at offset."},
	{"P", "push(len key val): Write east."},
	{"Q", "query(x y len): Read at offset."},
	{"R", "random(min max): Random value."},
	{"S", "south: Move south, or bang."},
	{"T", "track(key len val): Read east."},
	{"U", "euclid(step max): Euclidean bang."},
	{"V", "variable(write read): Read/write var."},
	{"W", "west: Move west, or bang."},
	{"X", "write(x y val): Write at offset."},
	{"Y", "yump(val): Output west operand."},
	{"Z", "lerp(rate target): Move toward input."},
	{"*", "bang: Trigger neighboring operators."},
	{"#", "comment: Halts a line."},
	{":", "midi(ch oct note vel len): Send note."},
	{"%", "mono(ch oct note vel len): Send mono."},
	{"!", "cc(channel knob value): Send MIDI CC."},
	{"?", "pitch bend(channel value): Send bend."},
	{";", "udp: Send UDP message."},
	{"=", "osc(path): Send OSC message."},
}

draw_operator_overview :: proc(app: ^App, font: k2.Font) {
	if !app.show_guide {
		return
	}

	screen_w := f32(k2.get_screen_width())
	screen_h := f32(k2.get_screen_height())
	k2.draw_rect({0, 0, screen_w, screen_h}, k2.Color{0x17, 0x17, 0x17, 0xf8})

	measure_size := f32(100)
	measure_em :: proc(text: string, size: f32, font: k2.Font) -> f32 {
		return k2.measure_text(text, size, font).x / size
	}
	entry_em: f32
	for entry in OPERATOR_OVERVIEW {
		entry_em = max(entry_em, GUIDE_TEXT_X_EM + measure_em(entry.text, measure_size, font))
	}
	title := "OPERATORS"
	hint := "Ctrl/Cmd+G or Esc to close"
	header_em :=
		measure_em(title, measure_size, font) * GUIDE_HEADER_EM +
		1 +
		measure_em(hint, measure_size, font)

	g := guide_layout(screen_w, screen_h, entry_em, header_em, len(OPERATOR_OVERVIEW))
	size := g.font_size
	k2.draw_text(title, {g.padding, g.padding}, size * GUIDE_HEADER_EM, SECONDARY, font)
	hint_w := k2.measure_text(hint, size, font).x
	k2.draw_text(hint, {screen_w - g.padding - hint_w, g.padding}, size, STATUS, font)

	y0 := g.padding + size * GUIDE_HEADER_EM * GUIDE_HEADER_LINE
	for entry, i in OPERATOR_OVERVIEW {
		x := g.padding + f32(i / g.rows) * g.column_w
		y := y0 + f32(i % g.rows) * size * GUIDE_LINE_EM
		k2.draw_text(entry.glyph, {x, y}, size, SECONDARY, font)
		k2.draw_text(entry.text, {x + size * GUIDE_TEXT_X_EM, y}, size, FG, font)
	}
}

GUIDE_TEXT_X_EM :: f32(1.8)
GUIDE_LINE_EM :: f32(1.3)
GUIDE_HEADER_EM :: f32(1.25)
GUIDE_HEADER_LINE :: f32(1.75)
GUIDE_COLUMN_GAP_EM :: f32(1.5)

Guide_Layout :: struct {
	font_size: f32,
	padding:   f32,
	column_w:  f32,
	columns:   int,
	rows:      int,
}

// Picks the column count that allows the largest text. There is no minimum
// size, so the whole guide fits any window.
guide_layout :: proc(screen_w, screen_h, entry_em, header_em: f32, count: int) -> (g: Guide_Layout) {
	g.padding = min(f32(MARGIN), min(screen_w, screen_h) * 0.05)
	w := screen_w - g.padding * 2
	h := screen_h - g.padding * 2
	for columns in 1 ..= count {
		rows := (count + columns - 1) / columns
		width_em := f32(columns) * entry_em + f32(columns - 1) * GUIDE_COLUMN_GAP_EM
		height_em := GUIDE_HEADER_EM * GUIDE_HEADER_LINE + f32(rows) * GUIDE_LINE_EM
		size := min(w / max(width_em, header_em), h / height_em)
		if size > g.font_size {
			g.font_size = size
			g.columns = columns
			g.rows = rows
		}
	}
	g.rows = max(g.rows, 1)
	g.column_w = (w + g.font_size * GUIDE_COLUMN_GAP_EM) / f32(max(g.columns, 1))
	return
}

cell_at_pointer :: proc(grid: orca.Grid, layout: Layout, m: k2.Vec2) -> (cx, cy: int) {
	fx := (m.x - layout.origin_x) / layout.cell_w
	fy := (m.y - layout.origin_y) / layout.cell_h
	if fx < 0 || fy < 0 {
		return -1, -1
	}
	cx, cy = int(fx), int(fy)
	if cx >= grid.width || cy >= grid.height {
		return -1, -1
	}
	return cx, cy
}

click_cell :: proc(app: ^App, layout: Layout, pointer: k2.Vec2) {
	x, y := cell_at_pointer(app.grid, layout, pointer)
	if x < 0 {
		return
	}
	app.cursor_x, app.cursor_y = x, y
	app.sel_active = false
	app.blink = 0
}

draw_hover_readout :: proc(
	hud: f32,
	grid: orca.Grid,
	marks: []orca.Mark,
	font: k2.Font,
	layout: Layout,
	cursor_x, cursor_y: int,
	cursor_fallback: bool,
) {
	cx, cy := cell_at_pointer(grid, layout, k2.get_mouse_position())
	name := ""
	is_argument := false
	if cx >= 0 {
		name, is_argument = cell_hint(grid, marks, cx, cy)
	}
	if name == "" &&
	   cursor_fallback &&
	   cursor_x >= 0 &&
	   cursor_x < grid.width &&
	   cursor_y >= 0 &&
	   cursor_y < grid.height {
		name, is_argument = cell_hint(grid, marks, cursor_x, cursor_y)
	}
	if name == "" {
		return
	}
	size := hud
	w := k2.measure_text(name, size, font).x
	available := max(f32(k2.get_screen_width()) - 2 * MARGIN, f32(1))
	if w > available {
		size *= available / w
		w = k2.measure_text(name, size, font).x
	}
	x := f32(k2.get_screen_width()) - MARGIN - w
	y := status_row_y(hud, 2)
	color := ARGUMENT_HINT if is_argument else SECONDARY
	k2.draw_text(name, {x, y}, size, color, font)
}

draw_selection :: proc(app: ^App, layout: Layout) {
	if !app.sel_active {
		return
	}
	x0, y0, x1, y1 := selection_rect(app)
	rect := k2.Rect {
		layout.origin_x + f32(x0) * layout.cell_w,
		layout.origin_y + f32(y0) * layout.cell_h,
		f32(x1 - x0 + 1) * layout.cell_w,
		f32(y1 - y0 + 1) * layout.cell_h,
	}
	k2.draw_rect(rect, SELECT)
}

draw_grid :: proc(
	grid: orca.Grid,
	marks: []orca.Mark,
	font: k2.Font,
	layout: Layout,
	base: k2.Color,
) {
	buf: [1]u8
	for y in 0 ..< grid.height {
		for x in 0 ..< grid.width {
			glyph := orca.grid_get(grid, x, y)
			mark := marks[y * grid.width + x]
			pos := k2.Vec2 {
				layout.origin_x + f32(x) * layout.cell_w,
				layout.origin_y + f32(y) * layout.cell_h,
			}
			color := base
			if glyph == orca.EMPTY_GLYPH {
				if x % RULER_SPACING == 0 && y % RULER_SPACING == 0 {
					glyph = '+'
					color = RULER
				} else {
					color = DIM
				}
			}
			switch {
			case .Haste_Input in mark:
				color = HASTE
			case .Output in mark:
				rect := k2.Rect{pos.x, pos.y, layout.cell_w, layout.cell_h}
				k2.draw_rect(rect, PROJECTED if .Projected in mark else OUTPUT_BG)
				color = OUTPUT_FG
			case .Input in mark:
				color = INPUT
			case .Lock in mark:
				color = LOCKED
			}
			buf[0] = glyph
			k2.draw_text(string(buf[:]), pos, layout.font_size, color, font)
			if .Projected in mark {
				thickness := PROJECTED_BORDER_THICKNESS
				if y == 0 || .Projected not_in marks[(y - 1) * grid.width + x] {
					k2.draw_rect({pos.x, pos.y, layout.cell_w, thickness}, PROJECTED)
				}
				if y == grid.height - 1 || .Projected not_in marks[(y + 1) * grid.width + x] {
					k2.draw_rect(
						{pos.x, pos.y + layout.cell_h - thickness, layout.cell_w, thickness},
						PROJECTED,
					)
				}
				if x == 0 || .Projected not_in marks[y * grid.width + x - 1] {
					k2.draw_rect({pos.x, pos.y, thickness, layout.cell_h}, PROJECTED)
				}
				if x == grid.width - 1 || .Projected not_in marks[y * grid.width + x + 1] {
					k2.draw_rect(
						{pos.x + layout.cell_w - thickness, pos.y, thickness, layout.cell_h},
						PROJECTED,
					)
				}
			}
		}
	}
}

draw_cursor :: proc(app: ^App, font: k2.Font, layout: Layout) {
	if !cursor_visible(app) {
		return
	}
	glyph := orca.grid_get(app.grid, app.cursor_x, app.cursor_y)
	if app.p2p_active && len(app.p2p.sims) > 0 {
		order := jam_sims_ordered(app)
		remotes := make([]p2p.Jam_Remote_Cell, len(order), context.temp_allocator)
		glyph, _ = jam_cell_at(app, app.cursor_x, app.cursor_y, order, remotes)
	}
	if glyph == orca.EMPTY_GLYPH {
		glyph = '@'
	}
	pos := k2.Vec2 {
		layout.origin_x + f32(app.cursor_x) * layout.cell_w,
		layout.origin_y + f32(app.cursor_y) * layout.cell_h,
	}
	rect := k2.Rect{pos.x, pos.y, layout.cell_w, layout.cell_h}
	k2.draw_rect(rect, CURSOR_BG)
	buf := [1]u8{glyph}
	k2.draw_text(string(buf[:]), pos, layout.font_size, CURSOR_FG, font)
}

draw_status :: proc(hud: f32, app: ^App, font: k2.Font, layout: Layout) {
	text: string
	if app.status_msg != "" {
		text = app.status_msg
	} else if sim, ok := viewed_sim(app); ok {
		who := sim.name if sim.name != "" else "player"
		text = fmt.tprintf(
			"viewing %s   %dx%d   %dt   read-only   ` to cycle",
			who,
			sim.grid.width,
			sim.grid.height,
			sim.tick,
		)
	} else {
		name := app.file_name if app.file_name != "" else "(unsaved)"
		mode := "  play" if app.playing else "  stop"
		if app.insert_mode {
			mode = fmt.tprintf("%s  ins", mode)
		}
		if app.midi.ok {
			mode = fmt.tprintf("%s  midi%s", mode, "+dev" if app.midi.has_dest else "")
		}
		if app.p2p_active {
			n := len(app.p2p.sims)
			hint := "  ` to view" if n > 0 else ""
			mode = fmt.tprintf("%s  %d remote%s", mode, n, hint)
		}
		text = fmt.tprintf(
			"%s   %dx%d   %d,%d   %df   %dbpm%s",
			name,
			app.grid.width,
			app.grid.height,
			app.cursor_x,
			app.cursor_y,
			app.tick,
			app.bpm,
			mode,
		)
	}
	size := hud
	k2.draw_text(text, {MARGIN, status_row_y(hud, 1)}, size, STATUS, font)
}

@(private = "file")
jam_sims_ordered :: proc(app: ^App) -> []^p2p.Peer_Sim {
	order := make([dynamic]^p2p.Peer_Sim, context.temp_allocator)
	for _, sim in app.p2p.sims {
		append(&order, sim)
	}
	slice.sort_by(order[:], proc(a, b: ^p2p.Peer_Sim) -> bool {return a.view_id < b.view_id})
	return order[:]
}

jam_cell_at :: proc(
	app: ^App,
	x, y: int,
	order: []^p2p.Peer_Sim,
	remotes: []p2p.Jam_Remote_Cell,
) -> (
	glyph: u8,
	tint: int,
) {
	local_glyph := orca.grid_get(app.grid, x, y)
	local_seq: u64 = 0
	if len(app.edit_seqs) == len(app.grid.cells) {
		local_seq = app.edit_seqs[y * app.grid.width + x]
	}
	for sim, i in order {
		rg: u8 = orca.EMPTY_GLYPH
		rs: u64 = 0
		if x < sim.grid.width && y < sim.grid.height {
			rg = orca.grid_get(sim.grid, x, y)
			if len(sim.seqs) == len(sim.grid.cells) {
				rs = sim.seqs[y * sim.grid.width + x]
			}
		}
		remotes[i] = p2p.Jam_Remote_Cell {
			glyph = rg,
			seq   = rs,
			tint  = sim.tint,
		}
	}
	return p2p.jam_pick(local_glyph, local_seq, remotes[:len(order)])
}

draw_jam_grid :: proc(app: ^App, font: k2.Font, layout: Layout) {
	order := jam_sims_ordered(app)
	remotes := make([]p2p.Jam_Remote_Cell, len(order), context.temp_allocator)
	grid := app.grid
	marks := app.marks
	buf: [1]u8
	for y in 0 ..< grid.height {
		for x in 0 ..< grid.width {
			glyph, jam_tint := jam_cell_at(app, x, y, order, remotes)
			mark := marks[y * grid.width + x]
			pos := k2.Vec2 {
				layout.origin_x + f32(x) * layout.cell_w,
				layout.origin_y + f32(y) * layout.cell_h,
			}
			base := FG if jam_tint == p2p.JAM_LOCAL else remote_tint(jam_tint)
			color := base
			if glyph == orca.EMPTY_GLYPH {
				if x % RULER_SPACING == 0 && y % RULER_SPACING == 0 {
					glyph = '+'
					color = RULER
				} else {
					color = DIM
				}
			}
			switch {
			case .Haste_Input in mark:
				color = HASTE
			case .Output in mark:
				rect := k2.Rect{pos.x, pos.y, layout.cell_w, layout.cell_h}
				k2.draw_rect(rect, PROJECTED if .Projected in mark else OUTPUT_BG)
				color = OUTPUT_FG
			case .Input in mark:
				color = INPUT
			case .Lock in mark:
				color = LOCKED
			}
			if jam_tint != p2p.JAM_LOCAL && glyph != orca.EMPTY_GLYPH && glyph != '+' {
				if !(.Haste_Input in mark || .Output in mark || .Input in mark || .Lock in mark) {
					color = remote_tint(jam_tint)
				}
			}
			buf[0] = glyph
			k2.draw_text(string(buf[:]), pos, layout.font_size, color, font)
			if .Projected in mark {
				thickness := PROJECTED_BORDER_THICKNESS
				if y == 0 || .Projected not_in marks[(y - 1) * grid.width + x] {
					k2.draw_rect({pos.x, pos.y, layout.cell_w, thickness}, PROJECTED)
				}
				if y == grid.height - 1 || .Projected not_in marks[(y + 1) * grid.width + x] {
					k2.draw_rect(
						{pos.x, pos.y + layout.cell_h - thickness, layout.cell_w, thickness},
						PROJECTED,
					)
				}
				if x == 0 || .Projected not_in marks[y * grid.width + x - 1] {
					k2.draw_rect({pos.x, pos.y, thickness, layout.cell_h}, PROJECTED)
				}
				if x == grid.width - 1 || .Projected not_in marks[y * grid.width + x + 1] {
					k2.draw_rect(
						{pos.x + layout.cell_w - thickness, pos.y, thickness, layout.cell_h},
						PROJECTED,
					)
				}
			}
		}
	}
}

draw_room_status :: proc(hud: f32, app: ^App, font: k2.Font, layout: Layout) {
	if !app.p2p_active {
		return
	}
	size := hud
	y := status_row_y(hud, 3)
	x := f32(MARGIN)

	room_name := app.p2p.room_name
	k2.draw_text(room_name, {x, y}, size, SECONDARY, font)
	x += f32(len(room_name)) * size * ADVANCE_EM + size * 1.1

	n := len(app.p2p.sims)
	peers_text := fmt.tprintf("%d peer%s", n, "" if n == 1 else "s")
	k2.draw_text(peers_text, {x, y}, size, STATUS, font)
	x += f32(len(peers_text)) * size * ADVANCE_EM + size * 1.1

	hash_text := p2p_hash_display(app.p2p.hash)
	k2.draw_text(hash_text, {x, y}, size, STATUS, font)
	x += f32(len(hash_text)) * size * ADVANCE_EM + size * 1.1

	k2.draw_text("^R copy id", {x, y}, size, STATUS, font)
}

apply_roster :: proc(app: ^App, res: p2p.Roster_Result) {
	for line in res.statuses {
		set_status(app, strings.clone(line))
	}
	if bpm, ok := res.bpm.?; ok {
		app.bpm = bpm
	}
	if playing, ok := res.playing.?; ok {
		app.playing = playing
	}
	if res.flush_notes {
		flush_notes(&app.midi, &app.sus)
	}
}

@(private = "file")
p2p_hash_display :: proc(hash: string) -> string {
	if len(hash) <= 16 {
		return hash
	}
	return fmt.tprintf("%s…%s", hash[:10], hash[len(hash) - 6:])
}

draw_legend :: proc(hud: f32, app: ^App, font: k2.Font, layout: Layout) {
	if !app.p2p_active || len(app.p2p.sims) == 0 {
		return
	}
	order := make([dynamic]^p2p.Peer_Sim, context.temp_allocator)
	for _, sim in app.p2p.sims {
		append(&order, sim)
	}
	slice.sort_by(order[:], proc(a, b: ^p2p.Peer_Sim) -> bool {return a.view_id < b.view_id})

	size := hud
	y := status_row_y(hud, 2)
	x := f32(MARGIN)
	dot := size * 0.6
	for sim in order {
		name := sim.name if sim.name != "" else "player"
		k2.draw_rect(k2.Rect{x, y + (size - dot) * 0.5, dot, dot}, remote_tint(sim.tint))
		x += dot + size * 0.35
		k2.draw_text(name, {x, y}, size, remote_tint(sim.tint), font)
		x += f32(len(name)) * size * ADVANCE_EM + size * 1.1
	}
}
