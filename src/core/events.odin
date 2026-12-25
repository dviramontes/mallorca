package core

Event :: union {
	Midi_Note_Event,
	Midi_CC_Event,
	Midi_PB_Event,
	Osc_Ints_Event,
	Udp_String_Event,
}

Midi_Note_Event :: struct {
	channel:  u8,
	octave:   u8,
	note:     u8,
	velocity: u8,
	duration: u8,
	mono:     bool,
}

Midi_CC_Event :: struct {
	channel: u8,
	control: u8,
	value:   u8,
}

Midi_PB_Event :: struct {
	channel: u8,
	lsb:     u8,
	msb:     u8,
}

OSC_INT_COUNT :: 35

Osc_Ints_Event :: struct {
	glyph:   u8,
	count:   u8,
	numbers: [OSC_INT_COUNT]u8,
}

UDP_STRING_COUNT :: 16

Udp_String_Event :: struct {
	count: u8,
	chars: [UDP_STRING_COUNT]u8,
}
