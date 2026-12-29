package main

import "core:math"
import "core:math/rand"

STEPS :: 16

Part :: enum u8 {
	Kick,
	Snap,
	Hiss,
	Ping,
	Zap,
	Voice,
}

Odds :: [Part][STEPS]f64

ODDS :: Odds {
	.Kick  = {1, 0.1, 0.2, 0.55, 0.15, 0.1, 0.7, 0.2, 0.3, 0.6, 0.85, 0.1, 0.25, 0.5, 0.2, 0.4},
	.Snap  = {0, 0.2, 0.1, 0.3, 1, 0.1, 0.2, 0.6, 0.1, 0.45, 0.1, 0.3, 0.9, 0.2, 0.4, 0.65},
	.Hiss  = {0.4, 0.6, 0.9, 0.5, 0.4, 0.7, 0.9, 0.6, 0.4, 0.6, 0.9, 0.7, 0.4, 0.8, 0.9, 0.6},
	.Ping  = {0.3, 0.5, 0.1, 0.8, 0.2, 0.4, 0.6, 0.1, 0.7, 0.2, 0.3, 0.8, 0.1, 0.5, 0.6, 0.2},
	.Zap   = {0.1, 0.2, 0.4, 0.1, 0.3, 0.6, 0.2, 0.5, 0.2, 0.3, 0.5, 0.1, 0.4, 0.2, 0.7, 0.5},
	.Voice = {0.6, 0.2, 0.5, 0.3, 0.1, 0.7, 0.3, 0.5, 0.65, 0.1, 0.4, 0.7, 0.2, 0.5, 0.3, 0.75},
}

Drum_Kind :: struct {
	tuned:    bool,
	freq:     f64,
	sweep:    f64,
	time:     f64,
	ratio:    f64,
	index:    f64,
	feedback: f64,
	decay:    f64,
	amp:      f64,
}

DRUMS :: [Part]Drum_Kind {
	.Kick  = {false, 48, 3.4, 0.09, 0.5, 0.4, 0, 0.42, 0.8},
	.Snap  = {false, 185, 1.2, 0.03, 1.47, 5, 1.7, 0.16, 0.55},
	.Hiss  = {false, 7400, 0.2, 0.01, 1.31, 4, 2, 0.04, 0.36},
	.Ping  = {true, 8, 0, 0.01, 1.414, 1.6, 0, 0.3, 0.24},
	.Zap   = {true, 5, 4.5, 0.07, 2.01, 2, 0.4, 0.12, 0.28},
	.Voice = {},
}

VOICE_AMP :: 0.5

uniform_random :: proc(e: ^Engine, low, high: f64) -> f64 {
	return rand.float64_range(low, high, rand.default_random_generator(&e.random))
}

coin :: proc(e: ^Engine, chance: f64) -> bool {
	return uniform_random(e, 0, 1) < chance
}

pick :: proc(e: ^Engine, options: []f64) -> f64 {
	return options[min(int(uniform_random(e, 0, f64(len(options)))), len(options) - 1)]
}

gauss :: proc(e: ^Engine, spread: f64) -> f64 {
	n := rand.norm_float64(rand.default_random_generator(&e.random))
	return clamp(n, -2.5, 2.5) * spread
}

exponential :: proc(e: ^Engine, low, high: f64) -> f64 {
	return low * math.pow(high / low, uniform_random(e, 0, 1))
}

pick_note :: proc(e: ^Engine) -> f64 {
	notes: [3]f64
	count := 0
	for k in e.figure.k {
		if k != 0 {
			notes[count] = e.figure.root * abs(k)
			count += 1
		}
	}
	return pick(e, notes[:count]) if count > 0 else e.figure.root
}

roll_dice :: proc(e: ^Engine, start: int) {
	odds, beginning := &e.odds, ODDS
	step := e.step
	for part in Part {
		chance := odds[part][step]
		over := chance + gauss(e, e.chaos * 0.35) - (1 - e.density)
		if e.density > 0 && over >= 0 && (part != .Voice || len(e.sample) > 0) {
			play_part(e, part, start, min(0.55 + over, 1))
			e.fired[part] = {start, step}
		}
		if coin(e, e.chaos * 0.12) {
			odds[part][step] = math.lerp(chance, uniform_random(e, 0, 1), 0.5)
		}
		odds[part][step] = math.lerp(odds[part][step], beginning[part][step], 0.03)
	}
	if start > e.rolling_until && coin(e, e.burst * 0.12) {
		start_roll(e, start)
	}
}

play_part :: proc(e: ^Engine, part: Part, start: int, amp: f64) {
	pan := 0.0 if part == .Kick else uniform_random(e, -0.7, 0.7)
	late := abs(gauss(e, e.chaos * 0.006))
	count := 1
	if coin(e, e.burst * (0.2 if part == .Kick else 0.6)) {
		count = int(pick(e, {2, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 5, 5, 6, 6, 6, 8, 8}))
	}
	ratio := pick(e, {1, 0.8, 0.65, 1.3})
	total := 0.0
	for i in 0 ..< count {
		total += math.pow(ratio, f64(i))
	}
	span := e.beat / SR / 4 * pick(e, {1, 1, 2})
	rising := math.pow(2, uniform_random(e, -0.3, 0.3))

	slice := f64(e.step)
	if coin(e, e.chaos * 0.8) {
		slice = math.floor(uniform_random(e, 0, STEPS))
	}
	cloud := Cloud {
		shift   = gauss(e, e.chaos * 150),
		speed   = pick(e, {0, 0.25, 0.5, -1, 2}) if coin(e, e.chaos) else 1,
		grain   = 0.02 * math.pow(2, gauss(e, e.chaos * 1.5)),
		scatter = e.chaos * 0.5,
	}
	hold := pick(e, {1, 2, 4}) if abs(cloud.speed) < 1 else 1

	at := late
	for i in 0 ..< count {
		gap := math.pow(ratio, f64(i)) / total * span
		loud := amp
		if count > 1 {
			loud *= math.lerp(f64(0.5), 0.9, f64(i) / f64(count - 1))
		}
		place := pan + f64(i) * 0.12
		if place > 0.8 {
			place = max(1.6 - place, -0.8)
		}
		bend := math.pow(rising, f64(i))
		begin := start + int(at * SR)
		if part == .Voice {
			cloud.amp, cloud.pan, cloud.rate = loud, place, bend
			start_cloud(e, cloud, slice, max(gap, 0.02) * hold, begin)
		} else {
			start_drum(e, part, loud, place, bend, begin)
		}
		at += gap
	}
}

start_drum :: proc(e: ^Engine, part: Part, amp, pan, bend: f64, start: int) {
	loose :: proc(e: ^Engine, x: f64, much: f64 = 1) -> f64 {
		return x * math.pow(2, gauss(e, e.chaos * 0.4 * much))
	}
	drums := DRUMS
	kind := drums[part]
	freq := kind.freq * (pick_note(e) if kind.tuned else 1)
	add(
		&e.drums,
		&e.drum_count,
		Drum {
			start = start,
			freq = loose(e, freq * bend, 0.15 if part == .Kick || kind.tuned else 1),
			sweep = loose(e, kind.sweep),
			time = loose(e, kind.time),
			ratio = loose(e, kind.ratio, 0.6),
			index = min(loose(e, kind.index), 12),
			feedback = kind.feedback,
			decay = clamp(loose(e, kind.decay, 1.2), 0.01, 0.8),
			gain = panned(pan, kind.amp * amp),
		},
	)
}

start_roll :: proc(e: ^Engine, start: int) {
	length := pick(e, {2, 3, 4, 6}) * e.beat / SR / 4
	slow, fast := exponential(e, 5, 14), exponential(e, 50, 260)
	if coin(e, 0.4) {
		slow, fast = fast, slow
	}
	add(
		&e.rolls,
		&e.roll_count,
		Roll {
			start = start,
			freq = pick_note(e) * pick(e, {2, 4, 8}),
			from = slow,
			to = fast,
			bend = math.pow(2, uniform_random(e, -1.5, 1.5)),
			length = length,
			step = 1,
			gain = panned(uniform_random(e, -0.6, 0.6), 0.26),
			until_pulse = 0,
		},
	)
	e.rolling_until = start + int(length * SR)
}

start_cloud :: proc(e: ^Engine, cloud: Cloud, slice, length: f64, start: int) {
	cloud := cloud
	cloud.start = start
	cloud.place = math.lerp(e.span[0], e.span[1], slice / STEPS)
	cloud.length = length
	cloud.gain = panned(cloud.pan, cloud.amp * VOICE_AMP)
	add(&e.clouds, &e.cloud_count, cloud)
}
