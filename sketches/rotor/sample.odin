package main

import "core:math"
import "core:strings"
import ma "vendor:miniaudio"

HILBERT :: 511

load_sample :: proc(path: string) -> (sample: [][2]f64, ok: bool) {
	config := ma.decoder_config_init(.f32, 1, SR)
	frames: u64
	data: rawptr
	name := strings.clone_to_cstring(path, context.temp_allocator)
	if ma.decode_file(name, &config, &frames, &data) != .SUCCESS || frames == 0 {
		return
	}
	defer ma.free(data, nil)
	mono := ([^]f32)(data)[:frames]
	sample = make([][2]f64, len(mono))
	weights: [HILBERT + 1]f64
	for i := 1; i <= HILBERT; i += 2 {
		weights[i] =
			2 / (math.PI * f64(i)) * (0.54 + 0.46 * math.cos(math.PI * f64(i) / (HILBERT + 1)))
	}
	for value, at in mono {
		turned := 0.0
		for i := 1; i <= HILBERT; i += 2 {
			if at - i >= 0 {
				turned += weights[i] * f64(mono[at - i])
			}
			if at + i < len(mono) {
				turned -= weights[i] * f64(mono[at + i])
			}
		}
		sample[at] = {f64(value), turned}
	}
	return sample, true
}
