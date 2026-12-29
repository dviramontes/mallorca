package main

import "core:math"

LOOP :: 8 * SR
ROOM :: 4096

Master :: struct {
	loop:      [LOOP][2]f64,
	head:      int,
	loop_at:   int,
	loop_from: int,
	loop_size: int,
	loop_for:  int,
	next_at:   int,
	next_size: int,
	next_for:  int,
	loop_mix:  f64,
	loudness:  f64,
	level:     f64,
	speech:    f64,
	dc:        [2]f64,
	low:       [2][2]f64,
	high:      [2]f64,
	room:      [4][ROOM]f64,
	damp:      [4]f64,
	room_at:   int,
	space:     f64,
	gain:      f64,
}

approach :: proc(seconds: f64) -> f64 {
	return 1 - math.exp(-1 / (seconds * SR))
}

play_master :: proc(e: ^Engine, body, beats, voice: ^[CHUNK][2]f64) {
	m := &e.master
	attack, release := approach(0.001), approach(0.05)
	dc, low, high :=
		approach(0.03),
		1 -
		math.exp(-math.TAU * PICTURE_HZ / SR),
		1 -
		math.exp(-math.TAU * f64(180) / SR)
	ease, recover := approach(0.05), approach(0.1)
	delays := [4]int{1423, 1867, 2311, 2969}
	for j in 0 ..< CHUNK {
		m.level += (e.mix[0] - m.level) * ease
		spoken := voice[j] * m.level
		said := abs(spoken.x + spoken.y)
		m.speech += (said - m.speech) * (attack if said > m.speech else release)
		under := 1 - e.mix[1] * clamp(m.speech * 4, 0, 1)
		sum := abs(beats[j].x + beats[j].y)
		m.loudness += (sum - m.loudness) * (attack if sum > m.loudness else release)
		rest := body[j] * 0.27 * (1 - clamp(m.loudness * 1.4, 0, 0.75)) + beats[j]
		dry := rest * under + spoken

		m.loop[m.head] = dry
		now := e.count + j
		if m.next_for > 0 && now >= m.next_at {
			m.loop_at, m.loop_size, m.loop_for = now, m.next_size, m.next_for
			m.loop_from = m.head - m.loop_size
			m.next_for = 0
		}
		since := now - m.loop_at
		on := since < m.loop_for
		m.loop_mix += ((1 if on else 0) - m.loop_mix) / 48
		sig := dry
		if m.loop_mix > 0.0001 {
			at := since % m.loop_size
			edge := clamp(f64(min(at, m.loop_size - at)) / 24, 0, 1)
			looped := m.loop[(m.loop_from + at) %% LOOP] * edge
			sig = dry + (looped - dry) * m.loop_mix
		}
		m.head = (m.head + 1) % LOOP

		sig *= 1.2
		m.dc += (sig - m.dc) * dc
		sig -= m.dc
		sig = {math.tanh(sig.x), math.tanh(sig.y)}

		m.low[0] += (sig - m.low[0]) * low
		m.low[1] += (m.low[0] - m.low[1]) * low
		e.ring[now % RING] = {f32(m.low[1].x), f32(m.low[1].y)}
		e.peak = {max(e.peak.x, f32(abs(sig.x))), max(e.peak.y, f32(abs(sig.y)))}

		m.high += (sig - m.high) * high
		send := (sig - m.high) * 0.35
		taps: [4]f64
		for &tap, i in taps {
			tap = m.room[i][(m.room_at - delays[i]) %% ROOM]
			m.damp[i] += (tap - m.damp[i]) * 0.55
			tap = m.damp[i]
		}
		half := (taps[0] + taps[1] + taps[2] + taps[3]) / 2
		for i in 0 ..< 4 {
			m.room[i][m.room_at] = (taps[i] - half) * 0.86 + (send.x if i % 2 == 0 else send.y)
		}
		m.room_at = (m.room_at + 1) % ROOM
		m.space += (e.wire[2] - m.space) * ease
		wet := [2]f64{taps[0] + taps[2], taps[1] + taps[3]}

		o := (sig + wet * m.space) * 0.8
		wanted := min(1, 0.9 / max(abs(o.x), abs(o.y), 1e-9))
		m.gain = wanted if wanted < m.gain else m.gain + (wanted - m.gain) * recover
		e.out[j] = {f32(o.x * m.gain), f32(o.y * m.gain)}
	}
}
