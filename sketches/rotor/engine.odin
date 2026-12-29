package main

import "core:math"
import "core:math/rand"
import "core:slice"
import "core:sync"
import "core:time"

SR :: 48000
CHUNK :: 480
LOOK :: 3
RING :: 1 << 16
HISTORY :: 240
SMOOTH :: 96
AGE_STEP :: 11
FADE :: 144
LATE :: 0.03
PICTURE_HZ :: 1400.0

W :: 1080
H :: 1920
CENTER :: [2]f64{540, 640}

LEVELS :: [3]f64{1, 0.9, 0.4}
INERTIA :: [3]f64{1, -1.7, 2.6}

Figure :: struct {
	root:  f64,
	k:     [3]f64,
	level: [3]f64,
	shape: int,
	phase: [3]f64,
	bend:  [3]f64,
	start: int,
	stop:  int,
}

Look :: struct {
	peak: [2]f32,
	hit:  bool,
}

Fired :: struct {
	at:   int,
	step: int,
}

Snapshot :: struct {
	figure:  Figure,
	beat:    f64,
	count:   int,
	clock:   time.Tick,
	turn:    f64,
	zoom:    f64,
	ink:     bool,
	size:    f64,
	step:    int,
	density: f64,
	chaos:   f64,
	burst:   f64,
	wire:    [3]f64,
	mix:     [2]f64,
	odds:    Odds,
	fired:   [Part]Fired,
	voiced:  bool,
	history: [HISTORY]Look,
	looks:   int,
}

Exchange :: struct {
	slots:   [3]Snapshot,
	writing: u32,
	spare:   u32,
	reading: u32,
}

FRESH :: 4

Engine :: struct {
	using state:   Snapshot,
	inbox:         Inbox,
	shared:        Exchange,
	ring:          [RING][2]f32,
	smooth:        [SMOOTH]f64,
	figures:       [4]Figure,
	spin:          [3]f64,
	heat:          f64,
	fold:          f64,
	drifts:        [3]Drift,
	to_turn:       f64,
	to_zoom:       f64,
	drag:          f64,
	drums:         [96]Drum,
	drum_count:    int,
	rolls:         [8]Roll,
	roll_count:    int,
	clouds:        [32]Cloud,
	cloud_count:   int,
	rolling_until: int,
	sample:        [][2]f64,
	span:          [2]f64,
	master:        Master,
	random:        rand.Default_Random_State,
	begun:         time.Tick,
	lead:          f64,
	tick:          f64,
	ticks:         int,
	hit:           bool,
	peak:          [2]f32,
	xs, ys:        [RING / AGE_STEP + 1]f64,
	out:           [CHUNK][2]f32,
	out_read:      int,
	slowest:       time.Duration,
	overruns:      int,
}

engine_init :: proc(e: ^Engine, bpm: f64, seed: u64) {
	e.beat = SR * 60 / bpm
	e.random = rand.create(seed)
	e.zoom, e.to_zoom = 420, 420
	e.odds = ODDS
	e.span = {0, 1.25}
	e.master.gain = 1
	e.mix = {2, 0.5}
	for &f in e.figures {
		f = figure_make(0, {}, SILENCE)
		f.stop = -FADE
	}
	e.figure = e.figures[0]
	for &f in e.fired {
		f = {-SR, -1}
	}
	for &d in e.drifts {
		d = {0.6, 0.6, 1, 0.6}
	}
	e.out_read = CHUNK
	total := 0.0
	for &h, i in e.smooth {
		h = 0.5 - 0.5 * math.cos(math.TAU * f64(i + 1) / (SMOOTH + 1))
		total += h
	}
	for &h in e.smooth {
		h /= total
	}
	e.shared.writing, e.shared.spare, e.shared.reading = 0, 1, 2
	e.begun = time.tick_now()
	e.clock = e.begun
	publish(e)
}

publish :: proc(e: ^Engine) {
	e.shared.slots[e.shared.writing] = e.state
	e.shared.writing = sync.atomic_exchange(&e.shared.spare, e.shared.writing | FRESH) &~ FRESH
}

latest :: proc(e: ^Engine) -> ^Snapshot {
	if sync.atomic_load(&e.shared.spare) & FRESH != 0 {
		e.shared.reading = sync.atomic_exchange(&e.shared.spare, e.shared.reading) &~ FRESH
	}
	return &e.shared.slots[e.shared.reading]
}

figure_make :: proc(note: f64, harmonics: [3]f64, shape: int) -> (f: Figure) {
	f.root = 440 * math.pow(2, (note - 45) / 12)
	f.k = harmonics * {1, -1, 1}
	total := 0.0
	levels := LEVELS
	for k, i in f.k {
		f.level[i] = levels[i] if k != 0 else 0
		total += f.level[i]
	}
	f.level /= max(total, 1)
	f.shape = shape
	f.stop = max(int)
	return
}

figure_play :: proc(e: ^Engine, f: ^Figure, out: ^[CHUNK][2]f64) {
	if e.count + CHUNK <= f.start || e.count >= f.stop + FADE {
		return
	}
	raw: [CHUNK + SMOOTH - 1]f64
	for &r, i in raw {
		b := f64(e.count - f.start + i - (SMOOTH - 1)) / e.beat
		r = shapes[f.shape].level(b) * clamp(9 - b, 0, 1) if b >= 0 else 0
	}
	speed := math.TAU * (f.root * f.k + e.spin / math.TAU) / SR
	bend_speed: [3]f64
	hot: [3]f64
	detune := [3]f64{1, 1.003, 0.998}
	for i in 0 ..< 3 {
		bend_speed[i] = math.TAU * f.root * max(abs(f.k[(i + 2) % 3]), 0.5) * detune[i] / SR
		hot[i] = e.heat * 4 * e.drifts[i].value
	}
	mix := min(e.fold * 4, 1)
	drive := math.PI * (0.5 + e.fold * 3)
	for &o, i in out {
		at := e.count + i
		fade := 1 - clamp(f64(at - f.stop) / FADE, 0, 1)
		z: [2]f64
		for j in 0 ..< 3 {
			if f.level[j] != 0 {
				s, c := math.sincos(
					f.phase[j] + (hot[j] * math.sin(f.bend[j]) if hot[j] > 0 else 0),
				)
				z += f.level[j] * [2]f64{c, s}
			}
			f.phase[j] += speed[j]
			f.bend[j] += bend_speed[j]
		}
		if mix > 0 {
			folded := [2]f64{math.sin(z.x * drive), math.sin(z.y * drive)}
			z = z + (folded - z) * mix
		}
		env := 0.0
		for h, j in e.smooth {
			env += h * raw[i + j]
		}
		o += z * env * fade
	}
	for j in 0 ..< 3 {
		f.phase[j] = math.mod(f.phase[j], math.TAU)
		f.bend[j] = math.mod(f.bend[j], math.TAU)
	}
}

schedule :: proc(e: ^Engine, arrived: time.Tick) -> int {
	frame := e.beat / SR / 4
	now := time.duration_seconds(time.tick_diff(e.begun, arrived))
	due := e.tick + math.round((now - e.tick) / frame) * frame
	if abs(now - due) > frame / 3 {
		e.tick, e.ticks = now, 1
	} else if due - e.tick > frame / 2 {
		e.ticks += 1
		e.tick = due + (now - due) * max(0.1, 1 / f64(e.ticks))
	}
	return max(int((e.tick + e.lead + LATE) * SR), e.count)
}

receive :: proc(e: ^Engine, m: Message) {
	v: [8]f64
	for value, i in m.values {
		v[i] = f64(value)
	}
	start := schedule(e, m.arrived)
	switch m.path {
	case 'r':
		f := figure_make(v[0], {v[1], v[2], v[3]}, int(m.values[4]) % len(shapes))
		f.start = start
		oldest := 0
		for &old, i in e.figures {
			old.stop = min(old.stop, start)
			if old.stop < e.figures[oldest].stop {
				oldest = i
			}
		}
		e.figures[oldest] = f
		e.figure = f
	case 'd':
		e.step = int(m.values[0]) % STEPS
		e.density, e.chaos, e.burst = v[1] / 35, v[2] / 35, v[3] / 35
		roll_dice(e, start)
	case 'w':
		e.wire = {v[0], v[1], v[2]} / 35
	case 'm':
		e.mix = {v[0] / 12, v[1] / 35}
	case 'x':
		if v[0] > 0 && v[1] > 0 {
			e.master.next_at = start
			e.master.next_size = max(int(v[0] * e.beat / 64), 32)
			e.master.next_for = min(int(v[1] * e.beat / 4), 6 * SR)
		}
	case 'v':
		if v[1] > 0 && v[6] > 0 && len(e.sample) > 0 {
			cloud := Cloud {
				rate    = math.pow(2, (v[2] - 12) / 12),
				speed   = v[3] / 12,
				grain   = 0.004 * math.pow(50, v[4] / 35),
				scatter = v[5] / 35,
				amp     = v[6] / 35,
			}
			start_cloud(e, cloud, math.mod(v[0], STEPS), v[1] * e.beat / SR / 4, start)
			e.fired[.Voice] = {start, -1}
		}
	case 'h':
		if v[0] > 0 {
			e.spin += INERTIA * v[0] * 0.5
			start_drum(e, .Kick, min(v[0] / 20, 1.2), 0, 1, start)
			e.hit = true
		}
	case 'c':
		e.to_turn = (v[0] - 18) * 5
		e.to_zoom = 220 + v[1] * 16
		e.ink = m.values[2] % 2 == 1
	}
}

make_chunk :: proc(e: ^Engine) {
	now := time.duration_seconds(time.tick_since(e.begun))
	lead := f64(e.count) / SR - now
	e.lead = lead if abs(lead - e.lead) > 0.05 else e.lead + (lead - e.lead) * 0.02
	for {
		message := inbox_pop(&e.inbox) or_break
		receive(e, message)
	}
	e.voiced = len(e.sample) > 0
	rates := [3]f64{1.3, 0.9, 2.1}
	for &d, i in e.drifts {
		play_drift(e, &d, rates[i])
	}
	e.heat += (e.wire[0] - e.heat) * 0.2
	e.fold += (e.wire[1] - e.fold) * 0.2
	body, beats, voice: [CHUNK][2]f64
	for &f in e.figures {
		figure_play(e, &f, &body)
	}
	e.spin *= math.pow(f64(0.92), f64(CHUNK) / 1600)
	play_voices(e, &beats, &voice)
	play_master(e, &body, &beats, &voice)
	ease := 1 - math.exp(-f64(CHUNK) / SR / 0.55)
	e.turn += (e.to_turn + sync.atomic_load(&e.drag) - e.turn) * ease
	e.zoom += (e.to_zoom - e.zoom) * ease
	e.count += CHUNK
	if e.count / CHUNK % LOOK == 0 {
		look(e)
	}
	e.clock = time.tick_now()
	publish(e)
}

project :: proc(z: [2]f64, w, turn, zoom: f64) -> [2]f64 {
	sa, ca := math.sincos(math.to_radians(turn))
	st, ct := math.sincos(0.3 * sa)
	depth := (w - 0.4) * 2.3
	x := z.x * ca + depth * sa
	d := depth * ca - z.x * sa
	y := z.y * ct - d * st
	d = d * ct + z.y * st
	s := zoom * 3.4 / (3.4 + d)
	return {CENTER.x + x * s, CENTER.y - y * s}
}

percentile :: proc(sorted: []f64, share: f64) -> f64 {
	at := share * f64(len(sorted) - 1)
	i := int(at)
	next := min(i + 1, len(sorted) - 1)
	return math.lerp(sorted[i], sorted[next], at - f64(i))
}

look :: proc(e: ^Engine) {
	span := min(e.beat, f64(e.count))
	n := 0
	for age := 0; f64(age) < span; age += AGE_STEP {
		sample := e.ring[(e.count - 1 - age) %% RING]
		p := project({f64(sample.x), f64(sample.y)}, f64(age) / e.beat, e.turn, e.zoom)
		e.xs[n], e.ys[n] = p.x, p.y
		n += 1
	}
	xs, ys := e.xs[:n], e.ys[:n]
	slice.sort(xs)
	slice.sort(ys)
	wide := percentile(xs, 0.99) - percentile(xs, 0.01)
	tall := percentile(ys, 0.99) - percentile(ys, 0.01)
	e.size += (math.sqrt(wide * tall) / W - e.size) * 0.3
	e.history[e.looks % HISTORY] = {e.peak, e.hit}
	e.looks += 1
	e.hit, e.peak = false, {}
}

fill :: proc(e: ^Engine, out: [][2]f32) {
	for &o in out {
		if e.out_read == CHUNK {
			start := time.tick_now()
			make_chunk(e)
			took := time.tick_since(start)
			e.slowest = max(e.slowest, took)
			e.overruns += int(took > 10 * time.Millisecond)
			e.out_read = 0
		}
		o = e.out[e.out_read]
		e.out_read += 1
	}
}
