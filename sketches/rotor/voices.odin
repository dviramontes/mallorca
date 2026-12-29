package main

import "core:math"
import "core:math/rand"

GRAINS :: 8

Drum :: struct {
	start:    int,
	age:      int,
	freq:     f64,
	sweep:    f64,
	time:     f64,
	ratio:    f64,
	index:    f64,
	feedback: f64,
	decay:    f64,
	gain:     [2]f64,
	phase:    f64,
	bend:     f64,
	last:     f64,
}

Roll :: struct {
	start:       int,
	age:         int,
	freq:        f64,
	from, to:    f64,
	bend:        f64,
	length:      f64,
	gain:        [2]f64,
	phase:       f64,
	other:       f64,
	step:        f64,
	until_pulse: f64,
	since_pulse: f64,
}

Grain :: struct {
	at:     f64,
	rate:   f64,
	age:    int,
	length: int,
}

Cloud :: struct {
	start:       int,
	age:         int,
	place:       f64,
	rate:        f64,
	speed:       f64,
	grain:       f64,
	scatter:     f64,
	shift:       f64,
	length:      f64,
	amp:         f64,
	pan:         f64,
	gain:        [2]f64,
	until_grain: f64,
	grains:      [GRAINS]Grain,
}

add :: proc(list: ^[$N]$T, count: ^int, item: T) {
	if count^ < N {
		list[count^] = item
		count^ += 1
	}
}

panned :: proc(pan, amp: f64) -> [2]f64 {
	s, c := math.sincos((clamp(pan, -1, 1) + 1) * math.PI / 4)
	return {c * amp, s * amp}
}

falling :: proc(t, length: f64) -> f64 {
	if t >= length {
		return 0
	}
	return 1 - (1 - math.exp(-5 * t / length)) / (1 - math.exp(f64(-5)))
}

turn_pair :: proc(z: [2]f64, phase: f64) -> [2]f64 {
	s, c := math.sincos(phase)
	return {z.x * c - z.y * s, z.x * s + z.y * c}
}

play_drum :: proc(d: ^Drum) -> (z: [2]f64, done: bool) {
	ATTACK :: 0.0008
	t := f64(d.age) / SR
	env := t / ATTACK if t < ATTACK else falling(t - ATTACK, d.decay)
	freq := clamp(d.freq * math.pow(2, d.sweep * falling(t, d.time)), 20, 16000)
	d.last = math.sin(d.bend + d.feedback * d.last)
	s, c := math.sincos(d.phase + d.last * d.index * math.sqrt(env))
	d.phase = math.mod(d.phase + math.TAU * freq / SR, math.TAU)
	d.bend = math.mod(d.bend + math.TAU * clamp(freq * d.ratio, 1, 18000) / SR, math.TAU)
	d.age += 1
	return {c, s} * env * d.gain, t > ATTACK + d.decay
}

play_roll :: proc(e: ^Engine, r: ^Roll) -> (z: [2]f64, done: bool) {
	t := f64(r.age) / SR
	along := t / r.length
	rate := r.from * math.pow(r.to / r.from, along)
	if r.until_pulse <= 0 {
		r.until_pulse += 1
		r.since_pulse = 0
		r.step = pick(e, {1, 1, 1.5, 2})
	}
	r.until_pulse -= rate / SR
	decay := clamp(1.8 / rate, 0.006, 0.12)
	env := math.exp(-6.9 * r.since_pulse / decay) - math.exp(-6.9 * r.since_pulse / 0.0006)
	r.since_pulse += f64(1) / SR
	freq := clamp(r.freq * math.pow(r.bend, along) * r.step, 20, 14000)
	s, c := math.sincos(r.phase + math.sin(r.other) * env * 2)
	r.phase = math.mod(r.phase + math.TAU * freq / SR, math.TAU)
	r.other = math.mod(r.other + math.TAU * freq * 1.41 / SR, math.TAU)
	edge := clamp(min(t / 0.002, (r.length - t) / 0.01), 0, 1)
	r.age += 1
	return {c, s} * env * edge * r.gain, t > r.length
}

play_cloud :: proc(e: ^Engine, c: ^Cloud) -> (z: [2]f64, done: bool) {
	t := f64(c.age) / SR
	if c.until_grain <= 0 {
		stray :=
			[3]f64{uniform_random(e, -1, 1), uniform_random(e, -1, 1), uniform_random(e, 0, 1)} *
			c.scatter
		c.until_grain += c.grain * SR / 4 / (1 - stray.z * 0.8)
		for &g in c.grains {
			if g.age >= g.length {
				g = {
					at     = (c.place + t * c.speed + stray.x * 0.3) * SR,
					rate   = c.rate * math.pow(2, stray.y * 0.7),
					length = max(int(c.grain * SR), 2),
				}
				break
			}
		}
	}
	c.until_grain -= 1
	for &g in c.grains {
		if g.age < g.length {
			at := math.floor(g.at)
			i, n := int(at), len(e.sample)
			here, next := e.sample[i %% n], e.sample[(i + 1) %% n]
			value := here + (next - here) * (g.at - at)
			z += value * (0.5 - 0.5 * math.cos(math.TAU * f64(g.age) / f64(g.length)))
			g.at += g.rate
			g.age += 1
		}
	}
	edge := clamp(min(t / 0.002, (c.length - t) / 0.01), 0, 1)
	c.age += 1
	return turn_pair(z, math.TAU * math.mod(c.shift * t, 1)) * 0.6 * edge * c.gain, t > c.length
}

play_voices :: proc(e: ^Engine, out, voice: ^[CHUNK][2]f64) {
	for i := 0; i < e.drum_count; {
		d, done := &e.drums[i], false
		for j := max(d.start + d.age - e.count, 0); j < CHUNK && !done; j += 1 {
			z: [2]f64
			z, done = play_drum(d)
			out[j] += z
		}
		if done {
			e.drum_count -= 1
			e.drums[i] = e.drums[e.drum_count]
		} else {
			i += 1
		}
	}
	for i := 0; i < e.roll_count; {
		r, done := &e.rolls[i], false
		for j := max(r.start + r.age - e.count, 0); j < CHUNK && !done; j += 1 {
			z: [2]f64
			z, done = play_roll(e, r)
			out[j] += z
		}
		if done {
			e.roll_count -= 1
			e.rolls[i] = e.rolls[e.roll_count]
		} else {
			i += 1
		}
	}
	for i := 0; i < e.cloud_count; {
		c, done := &e.clouds[i], false
		for j := max(c.start + c.age - e.count, 0); j < CHUNK && !done; j += 1 {
			z: [2]f64
			z, done = play_cloud(e, c)
			voice[j] += z
		}
		if done {
			e.cloud_count -= 1
			e.clouds[i] = e.clouds[e.cloud_count]
		} else {
			i += 1
		}
	}
}

Drift :: struct {
	from, to: f64,
	at:       f64,
	value:    f64,
}

play_drift :: proc(e: ^Engine, d: ^Drift, rate: f64) {
	d.at += rate * CHUNK / SR
	if d.at >= 1 {
		d.at -= 1
		d.from, d.to = d.to, rand.float64_range(0.3, 1, rand.default_random_generator(&e.random))
	}
	d.value = math.lerp(d.from, d.to, d.at * d.at * (3 - 2 * d.at))
}
