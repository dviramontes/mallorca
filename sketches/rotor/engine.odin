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
VOICES :: 96
SMOOTH :: 96
AGE_STEP :: 11

W :: 1080
H :: 1920
CENTER :: [2]f64{540, 640}

LEVELS :: [3]f64{1, 0.9, 0.4}
INERTIA :: [3]f64{1, -1.7, 2.6}

Sound :: enum u8 {
	Hit,
	Tone,
	Click,
	Tick,
	Jolt,
}

Voice :: struct {
	kind:  Sound,
	value: f64,
	pan:   f64,
	age:   int,
	noise: f64,
}

Figure :: struct {
	root:  f64,
	k:     [3]f64,
	level: [3]f64,
	shape: int,
	phase: [3]f64,
	age:   int,
	id:    int,
}

Look :: struct {
	peak:  [2]f32,
	fired: bit_set[Sound;u8],
}

Recent :: struct {
	at:    int,
	value: f64,
}

Box :: struct {
	x0, y0, x1, y1: f64,
}

Snapshot :: struct {
	figure:  Figure,
	beat:    f64,
	count:   int,
	clock:   time.Tick,
	turn:    f64,
	zoom:    f64,
	ink:     bool,
	box:     Box,
	same:    f64,
	size:    f64,
	spin:    [3]f64,
	recent:  [Sound]Recent,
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
	using state: Snapshot,
	inbox:       Inbox,
	shared:      Exchange,
	ring:        [RING][2]f32,
	smooth:      [SMOOTH]f64,
	leaving:     Figure,
	rotor:       [3]f64,
	to_turn:     f64,
	to_zoom:     f64,
	drag:        f64,
	voices:      [VOICES]Voice,
	voice_count: int,
	random:      rand.Default_Random_State,
	heard_size:  f64,
	last_turn:   f64,
	turns:       int,
	quiet:       int,
	fired:       bit_set[Sound;u8],
	peak:        [2]f32,
	xs, ys:      [RING / AGE_STEP + 1]f64,
	out:         [CHUNK][2]f32,
	out_read:    int,
	slowest:     time.Duration,
	overruns:    int,
}

engine_init :: proc(e: ^Engine, bpm: f64, seed: u64) {
	e.beat = SR * 60 / bpm
	e.random = rand.create(seed)
	e.zoom, e.to_zoom = 420, 420
	e.same = 1
	e.box = {CENTER.x, CENTER.y, CENTER.x, CENTER.y}
	e.figure = figure_make(0, {}, SILENCE, {})
	e.out_read = CHUNK
	total := 0.0
	for &h, i in e.smooth {
		h = 0.5 - 0.5 * math.cos(math.TAU * f64(i + 1) / (SMOOTH + 1))
		total += h
	}
	for &h in e.smooth {
		h /= total
	}
	for &r in e.recent {
		r.at = -SR
	}
	e.shared.writing, e.shared.spare, e.shared.reading = 0, 1, 2
	e.clock = time.tick_now()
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

figure_make :: proc(note: f64, harmonics: [3]f64, shape: int, phase: [3]f64) -> (f: Figure) {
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
	f.phase = phase
	return
}

figure_play :: proc(
	f: ^Figure,
	spin: [3]f64,
	beat: f64,
	smooth: ^[SMOOTH]f64,
	out: ^[CHUNK][2]f64,
) {
	raw: [CHUNK + SMOOTH - 1]f64
	for &r, i in raw {
		b := f64(f.age + i - (SMOOTH - 1)) / beat
		r = shapes[f.shape].level(b) * clamp(9 - b, 0, 1) if b >= 0 else 0
	}
	speed := (math.TAU * f.root * f.k + spin) / SR
	for &o, i in out {
		z: [2]f64
		for j in 0 ..< 3 {
			if f.level[j] != 0 {
				s, c := math.sincos(f.phase[j] + speed[j] * f64(i + 1))
				z += f.level[j] * [2]f64{c, s}
			}
		}
		env := 0.0
		for h, j in smooth {
			env += h * raw[i + j]
		}
		o = z * env
	}
	for &p, j in f.phase {
		p = math.mod(p + speed[j] * CHUNK, math.TAU)
	}
	f.age += CHUNK
}

receive :: proc(e: ^Engine, m: Message) {
	v: [8]f64
	for value, i in m.values {
		v[i] = f64(value)
	}
	switch m.path {
	case 'r':
		id := e.figure.id + 1
		e.leaving = e.figure
		e.figure = figure_make(v[0], {v[1], v[2], v[3]}, int(m.values[4]) % len(shapes), e.rotor)
		e.figure.id = id
	case 'h':
		e.spin += INERTIA * v[0] * 0.5
		fire(e, .Hit, v[0])
	case 'c':
		e.to_turn = (v[0] - 18) * 5
		e.to_zoom = 220 + v[1] * 16
		e.ink = m.values[2] % 2 == 1
	}
}

fire :: proc(e: ^Engine, kind: Sound, value: f64) {
	e.fired += {kind}
	e.recent[kind] = {e.count, value}
	if e.voice_count == VOICES {
		return
	}
	gen := rand.default_random_generator(&e.random)
	voice := Voice {
		kind  = kind,
		value = value,
		pan   = 0.5,
		noise = rand.norm_float64(gen),
	}
	switch kind {
	case .Tone:
		for voice.value > 2400 {
			voice.value /= 2
		}
		voice.pan = rand.float64_range(0.2, 0.8, gen)
	case .Click:
		voice.pan = 0.2 + 0.6 * min(value / 110, 1)
	case .Tick:
		voice.pan = 0.75
	case .Hit, .Jolt:
	}
	e.voices[e.voice_count] = voice
	e.voice_count += 1
}

voice_sample :: proc(v: ^Voice, gen: rand.Generator) -> (s: f64) {
	t := f64(v.age) / SR
	switch v.kind {
	case .Hit:
		s = 0.75 * math.sin(math.TAU * (48 * t + 5.5 * (1 - math.exp(-t * 32)))) * math.exp(-t * 9)
		if t < 0.05 {
			s += 0.18 * rand.norm_float64(gen) * math.exp(-t * 260)
		}
		s *= min(v.value / 12, 1.3)
	case .Tone:
		bend := 1.2 * math.sin(2 * math.TAU * v.value * t) * math.exp(-t * 20)
		s = 0.13 * math.sin(math.TAU * v.value * t + bend) * math.exp(-t * 12)
	case .Click:
		s = 0.10 * math.sin(math.TAU * 3100 * t) * math.exp(-t * 420)
	case .Tick:
		s = 0.07 * math.sin(math.TAU * 6200 * t) * math.exp(-t * 700)
	case .Jolt:
		noise := rand.norm_float64(gen)
		s = 0.11 * (1 - v.value) * (noise - v.noise) * math.exp(-t * 26)
		v.noise = noise
	}
	return s * min(f64(v.age) / 47, 1)
}

play_voices :: proc(e: ^Engine, out: ^[CHUNK][2]f64, duck: ^[CHUNK]f64) {
	gen := rand.default_random_generator(&e.random)
	for i := 0; i < e.voice_count; {
		v := &e.voices[i]
		gain := [2]f64{math.sqrt(1 - v.pan), math.sqrt(v.pan)} * 1.41
		for j in 0 ..< CHUNK {
			if v.kind == .Hit {
				duck[j] = min(duck[j], 1 - 0.55 * math.exp(-f64(v.age) / SR * 11))
			}
			out[j] += voice_sample(v, gen) * gain
			v.age += 1
		}
		if v.age >= SR / 2 {
			e.voice_count -= 1
			e.voices[i] = e.voices[e.voice_count]
		} else {
			i += 1
		}
	}
}

make_chunk :: proc(e: ^Engine) {
	for {
		message := inbox_pop(&e.inbox) or_break
		receive(e, message)
	}
	body: [CHUNK][2]f64
	figure_play(&e.figure, e.spin, e.beat, &e.smooth, &body)
	if e.leaving.age > 0 {
		old: [CHUNK][2]f64
		figure_play(&e.leaving, e.spin, e.beat, &e.smooth, &old)
		for i in 0 ..< 144 {
			body[i] += old[i] * (1 - f64(i) / 144)
		}
		e.leaving = {}
	}
	e.rotor += e.spin * CHUNK / SR
	e.spin *= math.pow(f64(0.92), f64(CHUNK) / 1600)
	for z, i in body {
		sample := [2]f32{f32(z.x), f32(z.y)}
		e.ring[(e.count + i) % RING] = sample
		e.peak = {max(e.peak.x, abs(sample.x)), max(e.peak.y, abs(sample.y))}
	}
	ease := 1 - math.exp(-f64(CHUNK) / SR / 0.55)
	e.turn += (e.to_turn + sync.atomic_load(&e.drag) - e.turn) * ease
	e.zoom += (e.to_zoom - e.zoom) * ease
	e.count += CHUNK
	if e.count / CHUNK % LOOK == 0 {
		look(e)
	}
	triggered: [CHUNK][2]f64
	duck: [CHUNK]f64
	for &d in duck {
		d = 1
	}
	play_voices(e, &triggered, &duck)
	for &o, i in e.out {
		mixed := (triggered[i] + 0.52 * body[i] * duck[i]) * 1.25
		o = {f32(math.tanh(mixed.x) * 0.6), f32(math.tanh(mixed.y) * 0.6)}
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

overlap :: proc(p, q: Box) -> f64 {
	area :: proc(b: Box) -> f64 {return (b.x1 - b.x0) * (b.y1 - b.y0)}
	inter := max(0, min(p.x1, q.x1) - max(p.x0, q.x0)) * max(0, min(p.y1, q.y1) - max(p.y0, q.y0))
	return inter / max(area(p) + area(q) - inter, 1e-9)
}

look :: proc(e: ^Engine) {
	span := min(e.beat, f64(e.figure.age))
	n := 0
	loudest: f64
	for age := 0; f64(age) < span; age += AGE_STEP {
		sample := e.ring[(e.count - 1 - age) %% RING]
		z := [2]f64{f64(sample.x), f64(sample.y)}
		p := project(z, f64(age) / e.beat, e.turn, e.zoom)
		e.xs[n], e.ys[n] = p.x, p.y
		loudest = max(loudest, z.x * z.x + z.y * z.y)
		n += 1
	}
	xs, ys := e.xs[:n], e.ys[:n]
	slice.sort(xs)
	slice.sort(ys)
	box := Box {
		percentile(xs, 0.01),
		percentile(ys, 0.01),
		percentile(xs, 0.99),
		percentile(ys, 0.99),
	}
	e.same, e.box = overlap(e.box, box), box
	e.size = math.sqrt((box.x1 - box.x0) * (box.y1 - box.y0)) / W
	audible := loudest > 0.01 * 0.01

	if audible && abs(e.size - e.heard_size) > 0.09 {
		e.heard_size = e.size
		fire(e, .Tone, e.figure.root * 2 * max(1, math.round(e.size * 10)))
	}
	if audible && math.floor(e.turn / 7.5) != math.floor(e.last_turn / 7.5) {
		fire(e, .Click, abs(e.turn))
	}
	e.last_turn = e.turn
	turns := int(e.rotor[1] / math.TAU)
	if audible && turns != e.turns {
		fire(e, .Tick, abs(e.spin[1]))
	}
	e.turns = turns
	e.quiet -= 1
	if audible && e.same < 0.62 && e.quiet <= 0 {
		e.quiet = 6
		fire(e, .Jolt, e.same)
		e.spin += INERTIA.zyx * (1 - e.same) * 10
	}
	e.history[e.looks % HISTORY] = {e.peak, e.fired}
	e.looks += 1
	e.fired, e.peak = {}, {}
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
